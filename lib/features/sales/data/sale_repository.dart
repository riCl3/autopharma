import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/constants/app_constants.dart';
import 'package:autopharma/core/data/document_number_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/gst_utils.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/employees/data/activity_logger.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

/// Payment modes for split payments (plan SA2).
abstract final class SalePaymentModes {
  static const String cash = 'cash';
  static const String upi = 'upi';
  static const String card = 'card';
  static const String credit = 'credit';

  static const List<String> all = [cash, upi, card, credit];

  static String label(String mode) => switch (mode) {
    cash => 'Cash',
    upi => 'UPI',
    card => 'Card',
    credit => 'Credit',
    _ => mode,
  };
}

/// One checkout line: a medicine quantity, optionally pinned to a batch
/// and carrying a line discount percent (plan SA3/SA4).
class SaleCheckoutItem {
  const SaleCheckoutItem({
    required this.medicineId,
    required this.quantity,
    this.batchId,
    this.lineDiscountPercent = 0,
    this.lineDiscountOverride = false,
  });

  final String medicineId;
  final int quantity;
  final String? batchId;
  final int lineDiscountPercent;
  final bool lineDiscountOverride;
}

class SalePaymentInput {
  const SalePaymentInput({
    required this.mode,
    required this.amountCents,
    this.reference,
  });

  final String mode;
  final int amountCents;
  final String? reference;
}

class CheckoutInput {
  const CheckoutInput({
    required this.items,
    this.payments = const [],
    this.customerId,
    this.prescriptionId,
    this.cartDiscountPercent = 0,
    this.discountOverride = false,
    this.cashier,
    this.employeeId,
    this.employeeRole,
    this.branchId = BranchConstants.mainBranchId,
    this.notes,
    this.date,
  });

  final List<SaleCheckoutItem> items;
  final List<SalePaymentInput> payments;
  final String? customerId;
  final String? prescriptionId;
  final int cartDiscountPercent;
  final bool discountOverride;
  final String? cashier;
  final String? employeeId;
  final String? employeeRole;
  final String branchId;
  final String? notes;
  final DateTime? date;
}

class SaleReturnLineInput {
  const SaleReturnLineInput({required this.saleItemId, required this.quantity});

  final int saleItemId;
  final int quantity;
}

/// A sale item with its remaining returnable quantity (plan SA8).
class ReturnableSaleItem {
  const ReturnableSaleItem({required this.item, required this.remaining});

  final SaleItem item;
  final int remaining;
}

/// Contract for sales data access (plan P5).
abstract class SaleRepository {
  Future<List<Sale>> getAll({
    DateTime? from,
    DateTime? to,
    String? customerId,
    String? status,
    String? invoiceQuery,
    String? branchId,
  });
  Future<Sale?> getById(String id);
  Future<List<SaleItem>> getItems(String saleId);
  Future<List<SaleItem>> getAllItems();
  Future<List<Payment>> getPayments(String saleId);

  /// Atomic checkout (plan SA3): validates stock/batches/expiry, deducts
  /// FEFO or the selected batch, writes movements, GST splits, payments.
  /// Overriding the discount cap needs [CheckoutInput.discountOverride]
  /// or per-line `lineDiscountOverride` (plan SA5).
  Future<Sale> createSale(CheckoutInput input);

  /// Void/cancel a completed sale: restores batch stock with
  /// `sale_return` movements and marks the sale cancelled (plan SA7).
  Future<void> cancelSale(
    String saleId, {
    String? reason,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  });

  Future<List<ReturnableSaleItem>> getReturnableItems(String saleId);

  Future<SaleReturn> createSaleReturn({
    required String saleId,
    required List<SaleReturnLineInput> lines,
    String? reason,
    String refundMode = 'cash',
    bool restock = true,
    DateTime? date,
    String? notes,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  });

  // Held bills (plan SA9)
  Future<HeldBill> saveHeldBill({
    String? label,
    required String cartJson,
    int discountPercent = 0,
  });
  Future<List<HeldBill>> getHeldBills();
  Future<void> deleteHeldBill(String id);

  // Legacy helpers retained for existing callers/tests.
  Future<void> insertSale(Sale sale);
  Future<void> insertItems(List<SaleItem> items);
}

/// Drift-backed implementation.
class SaleRepositoryImpl implements SaleRepository {
  SaleRepositoryImpl(this._db);

  final AppDatabase _db;
  final _uuid = const Uuid();
  late final _inventory = InventoryRepositoryImpl(_db);
  late final _docNumbers = DocumentNumberService(_db);

  @override
  Future<List<Sale>> getAll({
    DateTime? from,
    DateTime? to,
    String? customerId,
    String? status,
    String? invoiceQuery,
    String? branchId,
  }) async {
    final query = _db.select(_db.sales)
      ..orderBy([(s) => OrderingTerm.desc(s.saleDate)]);
    if (from != null) {
      query.where((s) => s.saleDate.isBiggerOrEqualValue(from));
    }
    if (to != null) {
      query.where((s) => s.saleDate.isSmallerOrEqualValue(to));
    }
    if (customerId != null) {
      query.where((s) => s.customerId.equals(customerId));
    }
    if (status != null) {
      query.where((s) => s.status.equals(status));
    }
    var rows = await query.get();
    if (branchId != null) {
      rows = rows
          .where((s) => BranchConstants.resolve(s.branchId) == branchId)
          .toList();
    }
    final q = invoiceQuery?.trim().toLowerCase();
    if (q != null && q.isNotEmpty) {
      rows = rows
          .where(
            (s) =>
                (s.invoiceNo?.toLowerCase().contains(q) ?? false) ||
                s.id.toLowerCase().contains(q),
          )
          .toList();
    }
    return rows;
  }

  @override
  Future<Sale?> getById(String id) =>
      (_db.select(_db.sales)..where((s) => s.id.equals(id))).getSingleOrNull();

  @override
  Future<List<SaleItem>> getItems(String saleId) =>
      (_db.select(_db.saleItems)..where((i) => i.saleId.equals(saleId))).get();

  @override
  Future<List<SaleItem>> getAllItems() => _db.select(_db.saleItems).get();

  @override
  Future<List<Payment>> getPayments(String saleId) async {
    final rows = await (_db.select(
      _db.payments,
    )..where((p) => p.saleId.equals(saleId))).get();
    rows.sort((a, b) => a.date.compareTo(b.date));
    return rows;
  }

  Future<Medicine> _getMedicine(String id) async {
    final medicine = await (_db.select(
      _db.medicines,
    )..where((m) => m.id.equals(id))).getSingleOrNull();
    if (medicine == null) throw DatabaseException('Medicine not found');
    if (!medicine.isActive) {
      throw ValidationException('Medicine ${medicine.name} is inactive');
    }
    return medicine;
  }

  Future<int> _maxDiscountPercent() async {
    try {
      final row = await (_db.select(
        _db.storeSettings,
      )..where((s) => s.id.equals('default'))).getSingleOrNull();
      return row?.maxDiscountPercent ?? AppConstants.maxDiscountPercent;
    } catch (_) {
      return AppConstants.maxDiscountPercent;
    }
  }

  void _assertDiscountAllowed(int percent, bool override, int maxPercent) {
    if (percent > maxPercent && !override) {
      throw ValidationException(
        'Discount above $maxPercent% needs a manager override code',
      );
    }
  }

  int _roundPercent(int amountCents, int percent) =>
      (2 * amountCents * percent + 100) ~/ 200;

  @override
  Future<Sale> createSale(CheckoutInput input) async {
    if (input.items.isEmpty) {
      throw ValidationException('Cart is empty');
    }
    final maxDiscount = await _maxDiscountPercent();
    _assertDiscountAllowed(
      input.cartDiscountPercent,
      input.discountOverride,
      maxDiscount,
    );
    for (final item in input.items) {
      if (item.quantity <= 0) {
        throw ValidationException('Quantity must be positive');
      }
      _assertDiscountAllowed(
        item.lineDiscountPercent,
        item.lineDiscountOverride,
        maxDiscount,
      );
    }
    final paidTotal = input.payments.fold<int>(
      0,
      (sum, p) => sum + p.amountCents,
    );
    for (final payment in input.payments) {
      if (payment.amountCents <= 0) {
        throw ValidationException('Payment amount must be greater than zero');
      }
      if (!SalePaymentModes.all.contains(payment.mode)) {
        throw ValidationException('Select a valid payment mode');
      }
    }

    final docNumber = await _docNumbers.nextDocumentNumber(
      docType: DocTypes.sale,
      date: input.date,
    );
    final saleId = _uuid.v4();
    final now = DateTime.now();
    final saleDate = input.date ?? now;

    return _db.transaction(() async {
      // ---- Resolve lines into batch allocations -------------------------
      final allocations = <_Allocation>[];
      final medicines = <String, Medicine>{};
      for (final item in input.items) {
        final medicine = await _getMedicine(item.medicineId);
        medicines[item.medicineId] = medicine;

        final batches = await (_db.select(
          _db.inventoryBatch,
        )..where((b) => b.medicineId.equals(item.medicineId))).get();
        final resolvedBranch = BranchConstants.resolve(input.branchId);
        final usable =
            batches
                .where(
                  (b) =>
                      BranchConstants.resolve(b.branchId) == resolvedBranch &&
                      !isBatchExpired(b.expiryDate),
                )
                .toList()
              ..sort((a, b) {
                final firm = a.expiryDate ?? DateTime(9999);
                final fbrm = b.expiryDate ?? DateTime(9999);
                return firm.compareTo(fbrm);
              });
        final available = usable.fold<int>(0, (s, b) => s + b.quantity);
        if (available < item.quantity) {
          throw ValidationException(
            'Insufficient usable stock for ${medicine.name} ($available available)',
          );
        }

        var remaining = item.quantity;
        if (item.batchId != null) {
          final batch = usable.where((b) => b.id == item.batchId).firstOrNull;
          if (batch == null) {
            throw ValidationException(
              'Selected batch for ${medicine.name} is expired or unavailable',
            );
          }
          if (batch.quantity < item.quantity) {
            throw ValidationException(
              'Batch ${batch.batchNumber} has only ${batch.quantity} units',
            );
          }
          allocations.add(
            _Allocation(
              item: item,
              medicine: medicine,
              batch: batch,
              quantity: item.quantity,
            ),
          );
          remaining = 0;
        } else {
          for (final batch in usable) {
            if (remaining <= 0) break;
            if (batch.quantity <= 0) continue;
            final take = remaining < batch.quantity
                ? remaining
                : batch.quantity;
            allocations.add(
              _Allocation(
                item: item,
                medicine: medicine,
                batch: batch,
                quantity: take,
              ),
            );
            remaining -= take;
          }
        }
        if (remaining > 0) {
          throw ValidationException(
            'Insufficient usable stock for ${medicine.name}',
          );
        }
      }

      // ---- Money: line discounts, cart discount, GST splits -------------
      var subtotalCents = 0;
      var lineDiscountsCents = 0;
      for (final a in allocations) {
        a.grossCents = a.quantity * a.unitPriceCents;
        a.lineDiscountCents = _roundPercent(
          a.grossCents,
          a.item.lineDiscountPercent,
        );
        a.netAfterLineCents = a.grossCents - a.lineDiscountCents;
        subtotalCents += a.grossCents;
        lineDiscountsCents += a.lineDiscountCents;
      }
      final afterLineCents = subtotalCents - lineDiscountsCents;
      final cartDiscountCents = _roundPercent(
        afterLineCents,
        input.cartDiscountPercent,
      );

      // Distribute the cart discount across allocations (last line takes
      // the rounding remainder) so shares sum exactly.
      var distributed = 0;
      for (var i = 0; i < allocations.length; i++) {
        final a = allocations[i];
        final int share;
        if (i == allocations.length - 1) {
          share = cartDiscountCents - distributed;
        } else if (afterLineCents == 0) {
          share = 0;
        } else {
          share = (a.netAfterLineCents * cartDiscountCents) ~/ afterLineCents;
        }
        distributed += share;
        a.cartDiscountShareCents = share;
        a.netCents = a.netAfterLineCents - share;
        final split = GstUtils.splitInclusive(a.netCents, a.medicine.gstRate);
        a.taxableCents = split.taxableCents;
        a.taxCents = split.taxCents;
      }

      final taxableCents = allocations.fold<int>(
        0,
        (s, a) => s + a.taxableCents,
      );
      final taxCents = allocations.fold<int>(0, (s, a) => s + a.taxCents);
      final totalCents = allocations.fold<int>(0, (s, a) => s + a.netCents);
      final totalDiscountCents = lineDiscountsCents + cartDiscountCents;

      if (paidTotal > totalCents) {
        throw ValidationException(
          'Payments exceed the bill total — record the excess as a '
          'customer advance after checkout, or reduce the payment',
        );
      }

      // ---- Persist header, lines, payments ------------------------------
      final sale = Sale(
        id: saleId,
        branchId: BranchConstants.resolve(input.branchId),
        invoiceNo: docNumber,
        customerId: input.customerId,
        subtotalCents: subtotalCents,
        discountCents: totalDiscountCents,
        taxableCents: taxableCents,
        taxCents: taxCents,
        roundOffCents: 0,
        totalCents: totalCents,
        paidCents: paidTotal,
        dueCents: totalCents - paidTotal,
        status: 'completed',
        cashier: input.cashier,
        employeeId: input.employeeId,
        notes: input.notes,
        prescriptionId: input.prescriptionId,
        saleDate: saleDate,
        createdAt: now,
      );
      await _db.into(_db.sales).insert(sale);
      if (input.prescriptionId != null) {
        final rx = await (_db.select(
          _db.prescriptions,
        )..where((p) => p.id.equals(input.prescriptionId!))).getSingleOrNull();
        if (rx != null && rx.saleId == null) {
          await (_db.update(
            _db.prescriptions,
          )..where((p) => p.id.equals(rx.id))).write(
            PrescriptionsCompanion(saleId: Value(saleId)),
          );
        }
      }

      for (final a in allocations) {
        await _db
            .into(_db.saleItems)
            .insert(
              SaleItemsCompanion.insert(
                saleId: saleId,
                medicineId: a.medicine.id,
                batchId: Value(a.batch.id),
                medicineName: Value(a.medicine.name),
                hsnCode: Value(a.medicine.hsnCode),
                gstRate: Value(a.medicine.gstRate),
                mrpCents: Value(a.medicine.mrpCents),
                quantity: a.quantity,
                unitPriceCents: a.unitPriceCents,
                subtotalCents: a.grossCents,
                discountCents: Value(
                  a.lineDiscountCents + a.cartDiscountShareCents,
                ),
                discountPercent: Value(a.item.lineDiscountPercent),
                taxableCents: Value(a.taxableCents),
                taxCents: Value(a.taxCents),
                lineTotalCents: Value(a.netCents),
                costCents: Value(
                  a.batch.purchasePriceCents ?? a.medicine.purchasePriceCents,
                ),
              ),
            );

        await _db
            .update(_db.inventoryBatch)
            .replace(
              a.batch.copyWith(
                quantity: a.batch.quantity - a.quantity,
                updatedAt: now,
              ),
            );
        await _inventory.recordMovement(
          batchId: a.batch.id,
          medicineId: a.medicine.id,
          type: StockMovementTypes.sale,
          quantity: -a.quantity,
          referenceId: saleId,
          createdAt: now,
          branchId: BranchConstants.resolve(input.branchId),
        );
      }

      for (final payment in input.payments) {
        await _db
            .into(_db.payments)
            .insert(
              Payment(
                id: _uuid.v4(),
                saleId: saleId,
                mode: payment.mode,
                amountCents: payment.amountCents,
                reference: payment.reference,
                date: saleDate,
                createdAt: now,
              ),
            );
      }

      for (final medicine in medicines.values) {
        await _inventory.syncMedicineStock(medicine);
      }
      await ActivityLogger.record(
        _db,
        employeeId: input.employeeId,
        employeeName: input.cashier,
        employeeRole: input.employeeRole,
        action: 'sale.created',
        entityType: 'sale',
        entityId: saleId,
        summary:
            'Created bill $docNumber • ${CurrencyUtils.format(totalCents)}',
        details: totalDiscountCents > 0
            ? 'Discount ${CurrencyUtils.format(totalDiscountCents)}'
            : null,
      );
      return sale;
    });
  }

  @override
  Future<void> cancelSale(
    String saleId, {
    String? reason,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  }) {
    return _db.transaction(() async {
      final sale = await getById(saleId);
      if (sale == null) throw DatabaseException('Sale not found');
      if (sale.status == 'cancelled') {
        throw ValidationException('Sale is already cancelled');
      }
      if (sale.status != 'completed') {
        throw ValidationException('Only completed sales can be cancelled');
      }
      final items = await getItems(saleId);
      final now = DateTime.now();
      for (final item in items) {
        if (item.batchId == null) continue;
        final batch = await (_db.select(
          _db.inventoryBatch,
        )..where((b) => b.id.equals(item.batchId!))).getSingleOrNull();
        if (batch == null) continue;
        await _db
            .update(_db.inventoryBatch)
            .replace(
              batch.copyWith(
                quantity: batch.quantity + item.quantity,
                updatedAt: now,
              ),
            );
        await _inventory.recordMovement(
          batchId: batch.id,
          medicineId: item.medicineId,
          type: StockMovementTypes.saleReturn,
          quantity: item.quantity,
          referenceId: saleId,
          note: reason ?? 'Sale cancelled',
          createdAt: now,
        );
      }
      await (_db.update(_db.sales)..where((s) => s.id.equals(saleId))).write(
        SalesCompanion(
          status: const Value('cancelled'),
          modifiedByEmployeeId: Value(employeeId),
          modifiedByName: Value(employeeName),
          notes: Value(reason ?? sale.notes),
        ),
      );
      final medIds = items.map((i) => i.medicineId).toSet();
      for (final id in medIds) {
        final med = await (_db.select(
          _db.medicines,
        )..where((m) => m.id.equals(id))).getSingleOrNull();
        if (med != null) await _inventory.syncMedicineStock(med);
      }
      await ActivityLogger.record(
        _db,
        employeeId: employeeId,
        employeeName: employeeName,
        employeeRole: employeeRole,
        action: 'sale.cancelled',
        entityType: 'sale',
        entityId: saleId,
        summary: 'Cancelled bill ${sale.invoiceNo ?? saleId}',
        details: reason,
      );
    });
  }

  @override
  Future<List<ReturnableSaleItem>> getReturnableItems(String saleId) async {
    final items = await getItems(saleId);
    final returns = await (_db.select(
      _db.saleReturnItems,
    )..where((r) => r.saleReturnId.isNotNull())).get();
    // Sum returned quantities per sale item across all returns of this sale.
    final returnIds = await (_db.select(
      _db.saleReturns,
    )..where((r) => r.saleId.equals(saleId))).get();
    final ids = returnIds.map((r) => r.id).toSet();
    final returnedByItem = <int, int>{};
    for (final r in returns) {
      if (ids.contains(r.saleReturnId)) {
        returnedByItem[r.saleItemId] =
            (returnedByItem[r.saleItemId] ?? 0) + r.quantity;
      }
    }
    return [
      for (final item in items)
        ReturnableSaleItem(
          item: item,
          remaining: item.quantity - (returnedByItem[item.id] ?? 0),
        ),
    ];
  }

  @override
  Future<SaleReturn> createSaleReturn({
    required String saleId,
    required List<SaleReturnLineInput> lines,
    String? reason,
    String refundMode = 'cash',
    bool restock = true,
    DateTime? date,
    String? notes,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  }) async {
    final sale = await getById(saleId);
    if (sale == null) throw DatabaseException('Sale not found');
    if (sale.status != 'completed') {
      throw ValidationException('Returns need a completed sale');
    }
    if (lines.isEmpty) {
      throw ValidationException('Select at least one item to return');
    }
    final docNumber = await _docNumbers.nextDocumentNumber(
      docType: DocTypes.saleReturn,
      date: date,
    );
    final returnId = _uuid.v4();
    final now = DateTime.now();

    return _db.transaction(() async {
      final returnable = await getReturnableItems(saleId);
      final byItemId = {for (final r in returnable) r.item.id: r};
      var totalCents = 0;
      final prepared = <(SaleReturnLineInput, SaleItem, int)>[];

      for (final line in lines) {
        if (line.quantity <= 0) {
          throw ValidationException('Return quantity must be positive');
        }
        final entry = byItemId[line.saleItemId];
        if (entry == null) {
          throw ValidationException('Return line does not belong to this sale');
        }
        if (line.quantity > entry.remaining) {
          throw ValidationException(
            'Cannot return ${line.quantity} — only ${entry.remaining} remaining '
            'for ${entry.item.medicineName ?? 'item'}',
          );
        }
        final credit =
            (entry.item.lineTotalCents * line.quantity) ~/ entry.item.quantity;
        totalCents += credit;
        prepared.add((line, entry.item, credit));
      }

      final header = SaleReturn(
        id: returnId,
        docNumber: docNumber,
        saleId: saleId,
        customerId: sale.customerId,
        returnDate: date ?? now,
        reason: reason,
        refundMode: refundMode,
        restock: restock,
        totalCents: totalCents,
        notes: notes,
        createdAt: now,
      );
      await _db.into(_db.saleReturns).insert(header);

      for (final (line, item, credit) in prepared) {
        InventoryBatchData? batch;
        if (item.batchId != null) {
          batch = await (_db.select(
            _db.inventoryBatch,
          )..where((b) => b.id.equals(item.batchId!))).getSingleOrNull();
        }
        if (restock) {
          if (batch == null) {
            throw ValidationException(
              'Original batch not found — turn off restock for damaged goods',
            );
          }
          if (isBatchExpired(batch.expiryDate)) {
            throw ValidationException(
              'Batch ${batch.batchNumber} is expired and cannot be restocked '
              'for sale — record the return without restock',
            );
          }
          await _db
              .update(_db.inventoryBatch)
              .replace(
                batch.copyWith(
                  quantity: batch.quantity + line.quantity,
                  updatedAt: now,
                ),
              );
          await _inventory.recordMovement(
            batchId: batch.id,
            medicineId: item.medicineId,
            type: StockMovementTypes.saleReturn,
            quantity: line.quantity,
            referenceId: returnId,
            note: reason,
            createdAt: now,
          );
        }
        await _db
            .into(_db.saleReturnItems)
            .insert(
              SaleReturnItem(
                id: _uuid.v4(),
                saleReturnId: returnId,
                saleItemId: item.id,
                medicineId: item.medicineId,
                batchId: batch?.id,
                quantity: line.quantity,
                unitPriceCents: item.unitPriceCents,
                lineTotalCents: credit,
              ),
            );
      }

      for (final medId in prepared.map((p) => p.$2.medicineId).toSet()) {
        final med = await (_db.select(
          _db.medicines,
        )..where((m) => m.id.equals(medId))).getSingleOrNull();
        if (med != null) await _inventory.syncMedicineStock(med);
      }
      if (employeeId != null || employeeName != null) {
        await (_db.update(_db.sales)..where((s) => s.id.equals(saleId))).write(
          SalesCompanion(
            modifiedByEmployeeId: Value(employeeId),
            modifiedByName: Value(employeeName),
          ),
        );
      }
      await ActivityLogger.record(
        _db,
        employeeId: employeeId,
        employeeName: employeeName,
        employeeRole: employeeRole,
        action: 'sale.returned',
        entityType: 'sale',
        entityId: returnId,
        summary:
            'Sale return $docNumber (${sale.invoiceNo ?? saleId}) • ${CurrencyUtils.format(totalCents)}',
        details: reason,
      );
      return header;
    });
  }

  // Held bills -------------------------------------------------------------

  @override
  Future<HeldBill> saveHeldBill({
    String? label,
    required String cartJson,
    int discountPercent = 0,
  }) async {
    final bill = HeldBill(
      id: _uuid.v4(),
      label: label,
      cartJson: cartJson,
      discountPercent: discountPercent,
      createdAt: DateTime.now(),
    );
    await _db.into(_db.heldBills).insert(bill);
    return bill;
  }

  @override
  Future<List<HeldBill>> getHeldBills() async {
    final rows = await (_db.select(
      _db.heldBills,
    )..orderBy([(b) => OrderingTerm.desc(b.createdAt)])).get();
    return rows;
  }

  @override
  Future<void> deleteHeldBill(String id) async {
    await (_db.delete(_db.heldBills)..where((b) => b.id.equals(id))).go();
  }

  /// Serialises a cart for held bills (plan SA9).
  static String encodeCartJson(List<Map<String, Object?>> lines) =>
      jsonEncode(lines);

  static List<Map<String, Object?>> decodeCartJson(String json) {
    final decoded = jsonDecode(json);
    if (decoded is! List) return [];
    return [for (final e in decoded) Map<String, Object?>.from(e as Map)];
  }

  @override
  Future<void> insertSale(Sale sale) => _db.into(_db.sales).insert(sale);

  @override
  Future<void> insertItems(List<SaleItem> items) =>
      Future.wait(items.map(_db.into(_db.saleItems).insert));
}

/// One batch allocation resolved during checkout.
class _Allocation {
  _Allocation({
    required this.item,
    required this.medicine,
    required this.batch,
    required this.quantity,
  });

  final SaleCheckoutItem item;
  final Medicine medicine;
  final InventoryBatchData batch;
  final int quantity;

  int get unitPriceCents => batch.sellingPriceCents ?? medicine.sellPriceCents;

  int grossCents = 0;
  int lineDiscountCents = 0;
  int netAfterLineCents = 0;
  int cartDiscountShareCents = 0;
  int netCents = 0;
  int taxableCents = 0;
  int taxCents = 0;
}
