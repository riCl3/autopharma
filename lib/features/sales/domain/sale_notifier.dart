import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:autopharma/core/constants/app_constants.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/logging/diagnostics.dart';
import 'package:autopharma/features/branches/domain/branch_notifier.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/inventory/data/medicine_repository.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';
import 'package:autopharma/features/settings/domain/settings_notifier.dart';

/// A line in the POS cart. Not persisted until checkout (plan SA3).
class CartItem {
  final String medicineId;
  final String medicineName;
  final int unitPriceCents;
  int quantity;

  /// Manually chosen batch (null = FEFO at checkout).
  String? batchId;
  String? batchNumber;

  /// Line discount percent (plan SA4/SA5).
  int discountPercent;
  bool discountOverride;
  final bool prescriptionRequired;

  CartItem({
    required this.medicineId,
    required this.medicineName,
    required this.unitPriceCents,
    this.quantity = 1,
    this.batchId,
    this.batchNumber,
    this.discountPercent = 0,
    this.discountOverride = false,
    this.prescriptionRequired = false,
  });

  int get grossCents => unitPriceCents * quantity;

  int get lineDiscountCents => (2 * grossCents * discountPercent + 100) ~/ 200;

  int get subtotalCents => grossCents - lineDiscountCents;

  CartItem copyWith({
    int? quantity,
    String? batchId,
    String? batchNumber,
    int? discountPercent,
    bool? discountOverride,
  }) => CartItem(
    medicineId: medicineId,
    medicineName: medicineName,
    unitPriceCents: unitPriceCents,
    quantity: quantity ?? this.quantity,
    batchId: batchId ?? this.batchId,
    batchNumber: batchNumber ?? this.batchNumber,
    discountPercent: discountPercent ?? this.discountPercent,
    discountOverride: discountOverride ?? this.discountOverride,
    prescriptionRequired: prescriptionRequired,
  );

  Map<String, Object?> toJson() => {
    'medicineId': medicineId,
    'quantity': quantity,
    'batchId': batchId,
    'discountPercent': discountPercent,
    'unitPriceCents': unitPriceCents,
  };
}

/// Combined view state: sales history + live cart + split payments.
class SaleState {
  final List<Sale> sales;
  final List<CartItem> cart;
  final List<SalePaymentInput> payments;
  final String? customerId;
  final String? customerName;
  final String? prescriptionId;
  final String? prescriptionLabel;
  final int exchangeCreditCents;
  final String? exchangeReturnDocNo;

  /// Cart-level discount percent (0–100) applied at billing.
  final int discountPercent;

  /// True when a manager override code authorised exceeding the limit.
  final bool discountOverride;

  SaleState({
    required this.sales,
    required this.cart,
    this.payments = const [],
    this.customerId,
    this.customerName,
    this.prescriptionId,
    this.prescriptionLabel,
    this.exchangeCreditCents = 0,
    this.exchangeReturnDocNo,
    this.discountPercent = 0,
    this.discountOverride = false,
  });

  int get itemCount => cart.fold(0, (sum, i) => sum + i.quantity);
  bool get hasRxItems => cart.any((i) => i.prescriptionRequired);

  /// Subtotal after line discounts, before the cart discount (paise).
  int get subtotalCents => cart.fold(0, (sum, i) => sum + i.subtotalCents);

  /// Sum of per-line discounts (paise).
  int get lineDiscountsCents =>
      cart.fold(0, (sum, i) => sum + i.lineDiscountCents);

  /// Cart-level discount amount in paise (round-half-up).
  int get discountCents => (2 * subtotalCents * discountPercent + 100) ~/ 200;

  /// Grand total payable after all discounts, in paise.
  int get totalCents => subtotalCents - discountCents;

  int get paidCents => payments.fold(0, (sum, p) => sum + p.amountCents);

  int get appliedExchangeCents {
    if (exchangeCreditCents <= 0) return 0;
    final remaining = totalCents - paidCents;
    if (remaining <= 0) return 0;
    return exchangeCreditCents < remaining ? exchangeCreditCents : remaining;
  }

  int get dueCents => totalCents - paidCents - appliedExchangeCents;

  SaleState copyWith({
    List<Sale>? sales,
    List<CartItem>? cart,
    List<SalePaymentInput>? payments,
    String? customerId,
    String? customerName,
    bool clearCustomer = false,
    String? prescriptionId,
    String? prescriptionLabel,
    bool clearPrescription = false,
    int? exchangeCreditCents,
    String? exchangeReturnDocNo,
    bool clearExchange = false,
    int? discountPercent,
    bool? discountOverride,
  }) => SaleState(
    sales: sales ?? this.sales,
    cart: cart ?? this.cart,
    payments: payments ?? this.payments,
    customerId: clearCustomer ? null : (customerId ?? this.customerId),
    customerName: clearCustomer ? null : (customerName ?? this.customerName),
    prescriptionId: clearPrescription
        ? null
        : (prescriptionId ?? this.prescriptionId),
    prescriptionLabel: clearPrescription
        ? null
        : (prescriptionLabel ?? this.prescriptionLabel),
    exchangeCreditCents: clearExchange
        ? 0
        : (exchangeCreditCents ?? this.exchangeCreditCents),
    exchangeReturnDocNo: clearExchange
        ? null
        : (exchangeReturnDocNo ?? this.exchangeReturnDocNo),
    discountPercent: discountPercent ?? this.discountPercent,
    discountOverride: discountOverride ?? this.discountOverride,
  );
}

/// Business logic for sales: cart, discounts, split payments, held
/// bills, and atomic checkout via [SaleRepository.createSale].
class SaleNotifier extends AsyncNotifier<SaleState> {
  SaleRepository get _saleRepo => ref.read(saleRepositoryProvider);
  MedicineRepository get _medRepo => ref.read(medicineRepositoryProvider);
  final _uuid = const Uuid();

  @override
  Future<SaleState> build() async {
    final branchId = ref.watch(activeBranchIdProvider);
    final sales = await _saleRepo.getAll(branchId: branchId);
    return SaleState(sales: sales, cart: []);
  }

  SaleState get _base => state.maybeWhen(
    data: (s) => s,
    orElse: () => SaleState(sales: [], cart: []),
  );

  List<CartItem> get cart => _base.cart;
  int get itemCount => _base.itemCount;
  int get totalCents => _base.totalCents;
  int get subtotalCents => _base.subtotalCents;
  int get discountCents => _base.discountCents;
  int get discountPercent => _base.discountPercent;
  List<SalePaymentInput> get payments => _base.payments;

  /// Adds a medicine to the cart (or increments qty if already present).
  void addToCart(Medicine medicine, {String? batchId, String? batchNumber}) {
    final base = _base;
    final existing = base.cart
        .where((c) => c.medicineId == medicine.id)
        .firstOrNull;
    if (existing != null) {
      if (existing.quantity < medicine.stock) {
        final newCart = [
          for (final c in base.cart)
            c.medicineId == medicine.id
                ? c.copyWith(quantity: c.quantity + 1)
                : c,
        ];
        state = AsyncValue.data(base.copyWith(cart: newCart));
      }
    } else {
      state = AsyncValue.data(
        base.copyWith(
          cart: [
            ...base.cart,
            CartItem(
              medicineId: medicine.id,
              medicineName: medicine.name,
              unitPriceCents: medicine.sellPriceCents,
              batchId: batchId,
              batchNumber: batchNumber,
              prescriptionRequired: medicine.prescriptionRequired,
            ),
          ],
        ),
      );
    }
  }

  void removeFromCart(String medicineId) {
    final base = _base;
    state = AsyncValue.data(
      base.copyWith(
        cart: base.cart.where((c) => c.medicineId != medicineId).toList(),
      ),
    );
  }

  void setQuantity(String medicineId, int quantity) {
    final base = _base;
    final newCart = [
      for (final c in base.cart)
        c.medicineId == medicineId
            ? c.copyWith(quantity: quantity.clamp(0, 1000))
            : c,
    ].where((c) => c.quantity > 0).toList();
    state = AsyncValue.data(base.copyWith(cart: newCart));
  }

  /// Pins (or clears) the batch for a cart line (plan SA4 batch picker).
  void setBatch(String medicineId, String? batchId, String? batchNumber) {
    final base = _base;
    state = AsyncValue.data(
      base.copyWith(
        cart: [
          for (final c in base.cart)
            c.medicineId == medicineId
                ? CartItem(
                    medicineId: c.medicineId,
                    medicineName: c.medicineName,
                    unitPriceCents: c.unitPriceCents,
                    quantity: c.quantity,
                    batchId: batchId,
                    batchNumber: batchNumber,
                    discountPercent: c.discountPercent,
                    discountOverride: c.discountOverride,
                  )
                : c,
        ],
      ),
    );
  }

  int get _maxDiscountPercent =>
      ref.read(settingsNotifierProvider).value?.maxDiscountPercent ??
      AppConstants.maxDiscountPercent;

  String get _overrideCode =>
      ref.read(settingsNotifierProvider).value?.managerOverrideCode ??
      AppConstants.managerOverrideCode;

  /// Sets a line discount percent; above the cap a manager override code
  /// is required (already sanitised by `_assertDiscountAllowed` logic).
  void setLineDiscount(
    String medicineId,
    int percent, {
    String? overrideCode,
    bool verifiedOverride = false,
  }) {
    if (percent < 0 || percent > 100) {
      throw ValidationException('Discount must be between 0 and 100%');
    }
    final base = _base;
    final line = base.cart.where((c) => c.medicineId == medicineId).firstOrNull;
    if (line == null) return;
    var override = line.discountOverride || verifiedOverride;
    final maxPct = _maxDiscountPercent;
    if (percent > maxPct) {
      if (overrideCode == _overrideCode) {
        override = true;
      } else if (!override) {
        throw ValidationException(
          'Discount above $maxPct% needs a manager override code',
        );
      }
    }
    state = AsyncValue.data(
      base.copyWith(
        cart: [
          for (final c in base.cart)
            c.medicineId == medicineId
                ? c.copyWith(
                    discountPercent: percent,
                    discountOverride: override,
                  )
                : c,
        ],
      ),
    );
  }

  /// Sets the cart discount percent at billing. Discounts above
  /// the configured max discount require a manager override code;
  /// pass [overrideCode] to authorise.
  void setDiscountPercent(
    int percent, {
    String? overrideCode,
    bool verifiedOverride = false,
  }) {
    if (percent < 0 || percent > 100) {
      throw ValidationException('Discount must be between 0 and 100%');
    }
    final base = _base;
    var override = base.discountOverride || verifiedOverride;
    final maxPct = _maxDiscountPercent;
    if (percent > maxPct) {
      if (overrideCode == _overrideCode) {
        override = true;
      } else if (!override) {
        throw ValidationException(
          'Discount above $maxPct% needs a manager override code',
        );
      }
    }
    state = AsyncValue.data(
      base.copyWith(discountPercent: percent, discountOverride: override),
    );
  }

  void addPayment(SalePaymentInput payment) {
    final base = _base;
    state = AsyncValue.data(
      base.copyWith(payments: [...base.payments, payment]),
    );
  }

  void removePaymentAt(int index) {
    final base = _base;
    state = AsyncValue.data(
      base.copyWith(
        payments: [
          for (var i = 0; i < base.payments.length; i++)
            if (i != index) base.payments[i],
        ],
      ),
    );
  }

  void setCustomer(String? customerId, String? customerName) {
    final base = _base;
    if (customerId == null) {
      state = AsyncValue.data(base.copyWith(clearCustomer: true));
    } else {
      state = AsyncValue.data(
        base.copyWith(customerId: customerId, customerName: customerName),
      );
    }
  }

  void setPrescription(String? prescriptionId, String? prescriptionLabel) {
    final base = _base;
    if (prescriptionId == null) {
      state = AsyncValue.data(base.copyWith(clearPrescription: true));
    } else {
      state = AsyncValue.data(
        base.copyWith(
          prescriptionId: prescriptionId,
          prescriptionLabel: prescriptionLabel,
        ),
      );
    }
  }

  void startExchange({
    String? customerId,
    String? customerName,
    required int creditCents,
    required String returnDocNo,
  }) {
    state = AsyncValue.data(
      _base.copyWith(
        cart: [],
        payments: [],
        discountPercent: 0,
        discountOverride: false,
        customerId: customerId,
        customerName: customerName,
        clearCustomer: customerId == null,
        exchangeCreditCents: creditCents,
        exchangeReturnDocNo: returnDocNo,
      ),
    );
  }

  void clearExchange() {
    state = AsyncValue.data(_base.copyWith(clearExchange: true));
  }

  void clearCart() {
    state = AsyncValue.data(
      _base.copyWith(
        cart: [],
        payments: [],
        clearCustomer: true,
        clearPrescription: true,
        clearExchange: true,
        discountPercent: 0,
        discountOverride: false,
      ),
    );
  }

  /// Completes the sale atomically via the repository (plan SA3).
  Future<Sale> checkout({String? customerId}) async {
    // Snapshot first: awaits below must not observe a rebuilt state.
    final current = state.requireValue;
    if (current.cart.isEmpty) {
      throw ValidationException('Cart is empty');
    }
    final resolvedCustomerId = customerId ?? current.customerId;
    final appliedExchange = current.appliedExchangeCents;
    final allPayments = [
      ...current.payments,
      if (appliedExchange > 0)
        SalePaymentInput(
          mode: SalePaymentModes.credit,
          amountCents: appliedExchange,
          reference: current.exchangeReturnDocNo,
        ),
    ];
    final notes = current.exchangeReturnDocNo == null
        ? null
        : 'Exchange against ${current.exchangeReturnDocNo}';
    final diagnostics = Diagnostics.instance;
    final actor = ref.read(authNotifierProvider).asData?.value.currentUser;
    try {
      final sale = await _saleRepo.createSale(
        CheckoutInput(
          items: [
            for (final item in current.cart)
              SaleCheckoutItem(
                medicineId: item.medicineId,
                quantity: item.quantity,
                batchId: item.batchId,
                lineDiscountPercent: item.discountPercent,
                lineDiscountOverride: item.discountOverride,
              ),
          ],
          payments: allPayments,
          customerId: resolvedCustomerId,
          prescriptionId: current.prescriptionId,
          cartDiscountPercent: current.discountPercent,
          discountOverride: current.discountOverride,
          cashier: actor?.name,
          employeeId: actor?.id,
          employeeRole: actor?.role,
          branchId: ref.read(activeBranchIdProvider),
          notes: notes,
        ),
      );
      diagnostics.info(
        'sale.completed',
        category: 'sales',
        data: {
          'sale_id': sale.id,
          'invoice_no': sale.invoiceNo,
          'total_cents': sale.totalCents,
          'items': current.cart.length,
          'payments': allPayments.length,
          'customer_id': resolvedCustomerId,
        },
      );
      clearCart();
      ref.invalidateSelf();
      return sale;
    } catch (e, st) {
      diagnostics.recordError(
        e,
        st,
        category: 'sales',
        data: {
          'action': 'sale.checkout',
          'items': current.cart.length,
          'payments': allPayments.length,
          'customer_id': resolvedCustomerId,
        },
      );
      rethrow;
    }
  }

  // Held bills (plan SA9) ----------------------------------------------------

  Future<HeldBill> holdCurrentBill({String? label}) async {
    final current = _base;
    if (current.cart.isEmpty) {
      throw ValidationException('Cart is empty');
    }
    final diagnostics = Diagnostics.instance;
    try {
      final bill = await _saleRepo.saveHeldBill(
        label: label,
        cartJson: SaleRepositoryImpl.encodeCartJson([
          for (final item in current.cart) item.toJson(),
        ]),
        discountPercent: current.discountPercent,
      );
      diagnostics.info(
        'sale.held',
        category: 'sales',
        data: {'held_bill_id': bill.id, 'items': current.cart.length},
      );
      clearCart();
      return bill;
    } catch (e, st) {
      diagnostics.recordError(
        e,
        st,
        category: 'sales',
        data: {'action': 'sale.hold', 'items': current.cart.length},
      );
      rethrow;
    }
  }

  Future<List<HeldBill>> getHeldBills() => _saleRepo.getHeldBills();

  Future<void> deleteHeldBill(String id) => _saleRepo.deleteHeldBill(id);

  /// Resumes a held bill into the cart, replacing the current cart.
  Future<void> resumeHeldBill(HeldBill bill) async {
    final lines = SaleRepositoryImpl.decodeCartJson(bill.cartJson);
    final medicines = await _medRepo.getAll();
    final byId = {for (final m in medicines) m.id: m};
    final cart = <CartItem>[];
    for (final line in lines) {
      final medicineId = line['medicineId'] as String?;
      final medicine = medicineId == null ? null : byId[medicineId];
      if (medicine == null) continue;
      cart.add(
        CartItem(
          medicineId: medicine.id,
          medicineName: medicine.name,
          unitPriceCents:
              (line['unitPriceCents'] as int?) ?? medicine.sellPriceCents,
          quantity: (line['quantity'] as int?) ?? 1,
          batchId: line['batchId'] as String?,
          discountPercent: (line['discountPercent'] as int?) ?? 0,
        ),
      );
    }
    state = AsyncValue.data(
      _base.copyWith(
        cart: cart,
        payments: [],
        discountPercent: bill.discountPercent,
        discountOverride: bill.discountPercent <= _maxDiscountPercent,
      ),
    );
  }

  /// Cancels a completed sale and restores its stock (plan SA7).
  Future<void> cancelSale(String saleId, {String? reason}) async {
    final diagnostics = Diagnostics.instance;
    final actor = ref.read(authNotifierProvider).asData?.value.currentUser;
    try {
      await _saleRepo.cancelSale(
        saleId,
        reason: reason,
        employeeId: actor?.id,
        employeeName: actor?.name,
        employeeRole: actor?.role,
      );
      diagnostics.info(
        'sale.cancelled',
        category: 'sales',
        data: {'sale_id': saleId, 'reason': reason},
      );
      ref.invalidateSelf();
    } catch (e, st) {
      diagnostics.recordError(
        e,
        st,
        category: 'sales',
        data: {'action': 'sale.cancel', 'sale_id': saleId},
      );
      rethrow;
    }
  }

  String newId() => _uuid.v4();
}

final saleRepositoryProvider = Provider<SaleRepository>((ref) {
  return SaleRepositoryImpl(ref.watch(appDatabaseProvider));
});

final saleNotifierProvider = AsyncNotifierProvider<SaleNotifier, SaleState>(
  SaleNotifier.new,
);
