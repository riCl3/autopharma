import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:autopharma/core/constants/app_constants.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/inventory/data/medicine_repository.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';

/// A line in the POS cart. Not persisted until checkout.
class CartItem {
  final String medicineId;
  final String medicineName;
  final int unitPriceCents;
  int quantity;

  CartItem({
    required this.medicineId,
    required this.medicineName,
    required this.unitPriceCents,
    this.quantity = 1,
  });

  int get subtotalCents => unitPriceCents * quantity;
}

/// Combined view state: sales history + live cart. Keeps the UI reactive.
class SaleState {
  final List<Sale> sales;
  final List<CartItem> cart;

  /// Cart-level discount percent (0–100) applied at billing.
  final int discountPercent;

  /// True when a manager override code authorised exceeding the limit.
  final bool discountOverride;

  SaleState({
    required this.sales,
    required this.cart,
    this.discountPercent = 0,
    this.discountOverride = false,
  });

  int get itemCount => cart.fold(0, (sum, i) => sum + i.quantity);

  /// Cart subtotal before discount, in paise.
  int get subtotalCents => cart.fold(0, (sum, i) => sum + i.subtotalCents);

  /// Discount amount in paise (round-half-up on the subtotal).
  int get discountCents => (2 * subtotalCents * discountPercent + 100) ~/ 200;

  /// Grand total payable after discount, in paise.
  int get totalCents => subtotalCents - discountCents;

  SaleState copyWith({
    List<Sale>? sales,
    List<CartItem>? cart,
    int? discountPercent,
    bool? discountOverride,
  }) => SaleState(
    sales: sales ?? this.sales,
    cart: cart ?? this.cart,
    discountPercent: discountPercent ?? this.discountPercent,
    discountOverride: discountOverride ?? this.discountOverride,
  );
}

/// Business logic for sales: cart management, stock validation, order creation.
class SaleNotifier extends AsyncNotifier<SaleState> {
  SaleRepository get _saleRepo => ref.read(saleRepositoryProvider);
  MedicineRepository get _medRepo => ref.read(medicineRepositoryProvider);
  final _uuid = const Uuid();

  @override
  Future<SaleState> build() async {
    final sales = await _saleRepo.getAll();
    return SaleState(sales: sales, cart: []);
  }

  List<CartItem> get cart =>
      state.maybeWhen(data: (s) => s.cart, orElse: () => const []);
  int get itemCount =>
      state.maybeWhen(data: (s) => s.itemCount, orElse: () => 0);
  int get totalCents =>
      state.maybeWhen(data: (s) => s.totalCents, orElse: () => 0);

  /// Adds a medicine to the cart (or increments qty if already present).
  void addToCart(Medicine medicine) {
    final base = state.maybeWhen(
      data: (s) => s,
      orElse: () => SaleState(sales: [], cart: []),
    );
    final existing = base.cart.firstWhereOrNull(
      (c) => c.medicineId == medicine.id,
    );
    if (existing != null) {
      if (existing.quantity < medicine.stock) {
        existing.quantity++;
        state = AsyncValue.data(
          base.copyWith(cart: List.unmodifiable(base.cart)),
        );
      }
    } else {
      final newCart = [
        ...base.cart,
        CartItem(
          medicineId: medicine.id,
          medicineName: medicine.name,
          unitPriceCents: medicine.sellPriceCents,
        ),
      ];
      state = AsyncValue.data(base.copyWith(cart: newCart));
    }
  }

  void removeFromCart(String medicineId) {
    final base = state.maybeWhen(
      data: (s) => s,
      orElse: () => SaleState(sales: [], cart: []),
    );
    final newCart = base.cart.where((c) => c.medicineId != medicineId).toList();
    state = AsyncValue.data(base.copyWith(cart: newCart));
  }

  void setQuantity(String medicineId, int quantity) {
    final base = state.maybeWhen(
      data: (s) => s,
      orElse: () => SaleState(sales: [], cart: []),
    );
    final newCart = base.cart
        .map((c) {
          if (c.medicineId == medicineId) {
            return CartItem(
              medicineId: c.medicineId,
              medicineName: c.medicineName,
              unitPriceCents: c.unitPriceCents,
              quantity: quantity.clamp(0, 1000),
            );
          }
          return c;
        })
        .where((c) => c.quantity > 0)
        .toList();
    state = AsyncValue.data(base.copyWith(cart: newCart));
  }

  void clearCart() {
    final base = state.maybeWhen(
      data: (s) => s,
      orElse: () => SaleState(sales: [], cart: []),
    );
    state = AsyncValue.data(
      base.copyWith(cart: [], discountPercent: 0, discountOverride: false),
    );
  }

  /// Sets the cart discount percent at billing. Discounts above
  /// [AppConstants.maxDiscountPercent] require a manager override code
  /// (interim local rule, plan A3/SA5); pass [overrideCode] to authorise.
  void setDiscountPercent(int percent, {String? overrideCode}) {
    if (percent < 0 || percent > 100) {
      throw ValidationException('Discount must be between 0 and 100%');
    }
    final base = state.maybeWhen(
      data: (s) => s,
      orElse: () => SaleState(sales: [], cart: []),
    );
    var needsOverride = percent > AppConstants.maxDiscountPercent;
    var override = base.discountOverride;
    if (needsOverride) {
      if (overrideCode == AppConstants.managerOverrideCode) {
        override = true;
      } else if (!override) {
        throw ValidationException(
          'Discount above ${AppConstants.maxDiscountPercent}% needs a manager override code',
        );
      }
    }
    state = AsyncValue.data(
      base.copyWith(discountPercent: percent, discountOverride: override),
    );
  }

  int get discountPercent =>
      state.maybeWhen(data: (s) => s.discountPercent, orElse: () => 0);
  int get discountCents =>
      state.maybeWhen(data: (s) => s.discountCents, orElse: () => 0);
  int get subtotalCents =>
      state.maybeWhen(data: (s) => s.subtotalCents, orElse: () => 0);

  /// Completes the sale: validates stock, decrements inventory, persists sale + items.
  Future<void> checkout({String? customerId}) async {
    // Snapshot first: awaits below must not observe a rebuilt state.
    final currentState = state.requireValue;
    final currentCart = currentState.cart;
    if (currentCart.isEmpty) throw ValidationException('Cart is empty');

    // Validate stock before mutating anything.
    for (final item in currentCart) {
      final med = await _medRepo.getById(item.medicineId);
      if (med == null) {
        throw ValidationException(
          'Medicine ${item.medicineName} no longer exists',
        );
      }
      if (med.stock < item.quantity) {
        throw ValidationException(
          'Insufficient stock for ${item.medicineName} (${med.stock} available)',
        );
      }
    }

    final saleId = _uuid.v4();
    final now = DateTime.now();

    // Re-validate the discount rule at checkout (repository-level guard).
    if (currentState.discountPercent > AppConstants.maxDiscountPercent &&
        !currentState.discountOverride) {
      throw ValidationException(
        'Discount above ${AppConstants.maxDiscountPercent}% needs a manager override code',
      );
    }

    await _saleRepo.insertSale(
      Sale(
        id: saleId,
        customerId: customerId,
        totalCents: currentState.totalCents,
        subtotalCents: currentState.subtotalCents,
        discountCents: currentState.discountCents,
        saleDate: now,
        createdAt: now,
      ),
    );

    await _saleRepo.insertItems(
      currentCart
          .map(
            (item) => SaleItem(
              id: 0,
              saleId: saleId,
              medicineId: item.medicineId,
              quantity: item.quantity,
              unitPriceCents: item.unitPriceCents,
              subtotalCents: item.subtotalCents,
            ),
          )
          .toList(),
    );

    for (final item in currentCart) {
      await _medRepo.decrementStock(item.medicineId, item.quantity);
    }

    clearCart();
    ref.invalidateSelf();
  }
}

extension _FirstWhereOrNull<T> on Iterable<T> {
  T? firstWhereOrNull(bool Function(T) test) {
    for (final element in this) {
      if (test(element)) return element;
    }
    return null;
  }
}

final saleRepositoryProvider = Provider<SaleRepository>((ref) {
  return SaleRepositoryImpl(ref.watch(appDatabaseProvider));
});

final saleNotifierProvider = AsyncNotifierProvider<SaleNotifier, SaleState>(
  SaleNotifier.new,
);
