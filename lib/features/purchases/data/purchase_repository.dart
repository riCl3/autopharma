import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/data/document_number_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/gst_utils.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/employees/data/activity_logger.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';

/// One incoming line of a purchase (plan P4-P3). Rates are GST-exclusive.
class PurchaseItemInput {
  const PurchaseItemInput({
    required this.medicineId,
    required this.batchNumber,
    required this.quantity,
    this.freeQuantity = 0,
    required this.rateCents,
    this.discountCents = 0,
    this.gstRate,
    this.manufacturingDate,
    this.expiryDate,
    this.purchaseOrderItemId,
  });

  final String medicineId;
  final String batchNumber;
  final int quantity;
  final int freeQuantity;
  final int rateCents;
  final int discountCents;

  /// Null = use the medicine's GST rate.
  final int? gstRate;
  final DateTime? manufacturingDate;
  final DateTime? expiryDate;
  final String? purchaseOrderItemId;
}

class CreatePurchaseInput {
  const CreatePurchaseInput({
    required this.supplierId,
    required this.items,
    this.invoiceNo,
    this.invoiceDate,
    this.dueDate,
    this.paidCents = 0,
    this.paymentMode = 'cash',
    this.purchaseOrderId,
    this.attachmentPath,
    this.notes,
    this.employeeId,
    this.employeeName,
    this.employeeRole,
    this.branchId,
  });

  final String supplierId;
  final List<PurchaseItemInput> items;
  final String? invoiceNo;
  final DateTime? invoiceDate;
  final DateTime? dueDate;
  final int paidCents;
  final String paymentMode;
  final String? purchaseOrderId;
  final String? attachmentPath;
  final String? notes;
  final String? employeeId;
  final String? employeeName;
  final String? employeeRole;
  final String? branchId;
}

class PurchaseReturnLineInput {
  const PurchaseReturnLineInput({
    required this.purchaseItemId,
    required this.quantity,
  });

  final String purchaseItemId;
  final int quantity;
}

/// A purchase whose total exceeds what has been paid (plan P4-P8).
class PendingPurchase {
  const PendingPurchase({required this.purchase, required this.supplierName});

  final Purchase purchase;
  final String supplierName;

  int get dueCents => purchase.totalCents - purchase.paidCents;
  bool get isOverdue =>
      purchase.dueDate != null &&
      purchase.dueDate!.isBefore(DateTime.now()) &&
      dueCents > 0;
}

/// Contract for purchase data access (plan P4).
abstract class PurchaseRepository {
  Future<Purchase> createPurchase(CreatePurchaseInput input);
  Future<List<Purchase>> getPurchases({
    String? supplierId,
    DateTime? from,
    DateTime? to,
    bool unpaidOnly = false,
    String? branchId,
  });
  Future<Purchase?> getById(String id);
  Future<List<PurchaseItem>> getItems(String purchaseId);

  /// Quantity of a purchase item not yet returned.
  Future<int> getReturnableQuantity(String purchaseItemId);

  /// Records a supplier payment against a purchase in one transaction:
  /// inserts the payment row and advances the purchase's paid total.
  Future<void> recordPurchasePayment({
    required String purchaseId,
    required int amountCents,
    required String mode,
    DateTime? date,
    String? reference,
    String? note,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  });

  Future<PurchaseReturn> createPurchaseReturn({
    required String purchaseId,
    required List<PurchaseReturnLineInput> lines,
    String? reason,
    DateTime? date,
    String? notes,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  });

  Future<List<PendingPurchase>> getPendingPurchases();

  // Purchase orders
  Future<PurchaseOrder> createPurchaseOrder({
    required String supplierId,
    required List<PurchaseItemInput> items,
    DateTime? expectedDate,
    String? notes,
  });
  Future<List<PurchaseOrder>> getPurchaseOrders();
  Future<List<PurchaseOrderItem>> getPurchaseOrderItems(String orderId);
  Future<void> setAttachmentPath(String purchaseId, String? path);
}

/// Drift-backed implementation.
class PurchaseRepositoryImpl implements PurchaseRepository {
  PurchaseRepositoryImpl(this._db);

  final AppDatabase _db;
  final _uuid = const Uuid();
  late final _inventory = InventoryRepositoryImpl(_db);
  late final _docNumbers = DocumentNumberService(_db);

  Future<Supplier> _getSupplier(String id) async {
    final supplier = await (_db.select(
      _db.suppliers,
    )..where((s) => s.id.equals(id))).getSingleOrNull();
    if (supplier == null) throw DatabaseException('Supplier not found');
    if (!supplier.isActive) {
      throw ValidationException('Supplier ${supplier.name} is inactive');
    }
    return supplier;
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

  void _validateItem(PurchaseItemInput item, Medicine medicine) {
    if (item.batchNumber.trim().isEmpty) {
      throw ValidationException(
        'Batch number is required for ${medicine.name}',
      );
    }
    if (item.quantity <= 0) {
      throw ValidationException(
        'Quantity must be positive for ${medicine.name}',
      );
    }
    if (item.freeQuantity < 0) {
      throw ValidationException('Free quantity cannot be negative');
    }
    if (item.rateCents < 0 || item.discountCents < 0) {
      throw ValidationException(
        'Rates cannot be negative for ${medicine.name}',
      );
    }
    if (item.discountCents > item.quantity * item.rateCents) {
      throw ValidationException(
        'Discount exceeds line amount for ${medicine.name}',
      );
    }
    GstUtils.assertAllowedRate(item.gstRate ?? medicine.gstRate);
    if (item.manufacturingDate != null &&
        item.expiryDate != null &&
        !item.manufacturingDate!.isBefore(item.expiryDate!)) {
      throw ValidationException(
        'Manufacturing date must be before expiry for ${medicine.name}',
      );
    }
  }

  /// Finds an existing batch in [branchId] for (medicine, batchNumber).
  Future<InventoryBatchData?> _findBatch(
    String medicineId,
    String batchNumber, {
    String branchId = BranchConstants.mainBranchId,
  }) async {
    final rows =
        await (_db.select(_db.inventoryBatch)..where(
              (b) =>
                  b.medicineId.equals(medicineId) &
                  b.batchNumber.equals(batchNumber.trim()),
            ))
            .get();
    final resolved = BranchConstants.resolve(branchId);
    return rows
        .where((b) => BranchConstants.resolve(b.branchId) == resolved)
        .firstOrNull;
  }

  @override
  Future<Purchase> createPurchase(CreatePurchaseInput input) async {
    final supplier = await _getSupplier(input.supplierId);
    if (input.items.isEmpty) {
      throw ValidationException('Add at least one item to the purchase');
    }
    // Resolve medicines and validate before opening the transaction.
    final medicines = <String, Medicine>{};
    for (final item in input.items) {
      final medicine = await _getMedicine(item.medicineId);
      medicines[item.medicineId] = medicine;
      _validateItem(item, medicine);
    }

    GstTotals previewTotals() => GstUtils.buildTotals([
      for (final item in input.items)
        GstLineInput(
          amountCents: item.quantity * item.rateCents,
          discountCents: item.discountCents,
          gstRate: item.gstRate ?? medicines[item.medicineId]!.gstRate,
          inclusive: false,
        ),
    ]);

    // Allocate the document number outside the main transaction.
    final docNumber = await _docNumbers.nextDocumentNumber(
      docType: DocTypes.purchase,
    );
    final purchaseId = _uuid.v4();
    final now = DateTime.now();
    final invoiceDate = input.invoiceDate ?? now;

    return _db.transaction(() async {
      final totals = previewTotals();
      final resolvedBranch = BranchConstants.resolve(input.branchId);
      final purchase = Purchase(
        id: purchaseId,
        branchId: resolvedBranch,
        docNumber: docNumber,
        supplierId: supplier.id,
        purchaseOrderId: input.purchaseOrderId,
        invoiceNo: input.invoiceNo,
        invoiceDate: invoiceDate,
        dueDate: input.dueDate,
        subtotalCents: totals.taxableCents,
        discountCents: totals.discountCents,
        taxCents: totals.taxCents,
        roundOffCents: 0,
        totalCents: totals.grossCents,
        paidCents: input.paidCents > 0 ? input.paidCents : 0,
        attachmentPath: input.attachmentPath,
        notes: input.notes,
        createdAt: now,
        updatedAt: now,
      );
      await _db.into(_db.purchases).insert(purchase);

      final affectedMedicines = <String>{};
      for (final item in input.items) {
        final medicine = medicines[item.medicineId]!;
        final gstRate = item.gstRate ?? medicine.gstRate;
        final lineTotals = GstUtils.buildTotals([
          GstLineInput(
            amountCents: item.quantity * item.rateCents,
            discountCents: item.discountCents,
            gstRate: gstRate,
            inclusive: false,
          ),
        ]);
        final receivedQty = item.quantity + item.freeQuantity;

        // Create or merge the inventory batch in the target branch.
        final existing = await _findBatch(
          item.medicineId,
          item.batchNumber,
          branchId: resolvedBranch,
        );
        final String batchId;
        if (existing != null) {
          batchId = existing.id;
          await _db
              .update(_db.inventoryBatch)
              .replace(
                existing.copyWith(
                  quantity: existing.quantity + receivedQty,
                  purchasePriceCents: Value(item.rateCents),
                  manufacturingDate: Value(
                    existing.manufacturingDate ?? item.manufacturingDate,
                  ),
                  expiryDate: Value(
                    existing.expiryDate ?? item.expiryDate,
                  ),
                  updatedAt: now,
                ),
              );
        } else {
          batchId = _uuid.v4();
          await _db
              .into(_db.inventoryBatch)
              .insert(
                InventoryBatchData(
                  id: batchId,
                  branchId: resolvedBranch,
                  medicineId: item.medicineId,
                  batchNumber: item.batchNumber.trim(),
                  quantity: receivedQty,
                  purchasePriceCents: item.rateCents,
                  sellingPriceCents: medicine.sellPriceCents,
                  manufacturingDate: item.manufacturingDate,
                  expiryDate: item.expiryDate,
                  createdAt: now,
                  updatedAt: now,
                ),
              );
        }

        await _inventory.recordMovement(
          batchId: batchId,
          medicineId: item.medicineId,
          type: StockMovementTypes.purchase,
          quantity: receivedQty,
          referenceId: purchaseId,
          branchId: resolvedBranch,
          createdAt: now,
        );

        await _db
            .into(_db.purchaseItems)
            .insert(
              PurchaseItem(
                id: _uuid.v4(),
                purchaseId: purchaseId,
                medicineId: item.medicineId,
                batchId: batchId,
                batchNumber: item.batchNumber.trim(),
                manufacturingDate: item.manufacturingDate,
                expiryDate: item.expiryDate,
                quantity: item.quantity,
                freeQuantity: item.freeQuantity,
                rateCents: item.rateCents,
                discountCents: item.discountCents,
                gstRate: gstRate,
                taxCents: lineTotals.taxCents,
                lineTotalCents: lineTotals.grossCents,
              ),
            );

        // Purchase-order receipt bookkeeping.
        if (item.purchaseOrderItemId != null) {
          final poItem =
              await (_db.select(_db.purchaseOrderItems)
                    ..where((i) => i.id.equals(item.purchaseOrderItemId!)))
                  .getSingleOrNull();
          if (poItem != null) {
            await (_db.update(
              _db.purchaseOrderItems,
            )..where((i) => i.id.equals(poItem.id))).write(
              PurchaseOrderItemsCompanion(
                receivedQuantity: Value(
                  poItem.receivedQuantity + item.quantity,
                ),
              ),
            );
          }
        }
        affectedMedicines.add(item.medicineId);
      }

      if (input.purchaseOrderId != null) {
        await _refreshPurchaseOrderStatus(input.purchaseOrderId!);
      }

      // Payment recorded against the purchase counts against the supplier
      // payable (plan S2/S4 formula), keeping one source of truth.
      if (input.paidCents > 0) {
        await _db
            .into(_db.supplierPayments)
            .insert(
              SupplierPayment(
                id: _uuid.v4(),
                supplierId: supplier.id,
                amountCents: input.paidCents,
                mode: input.paymentMode,
                date: invoiceDate,
                reference: input.invoiceNo ?? docNumber,
                note: 'Purchase $docNumber',
                createdAt: now,
              ),
            );
      }

      for (final medicineId in affectedMedicines) {
        final medicine = await _getMedicine(medicineId);
        await _inventory.syncMedicineStock(medicine);
      }
      await ActivityLogger.record(
        _db,
        employeeId: input.employeeId,
        employeeName: input.employeeName,
        employeeRole: input.employeeRole,
        action: 'purchase.created',
        entityType: 'purchase',
        entityId: purchaseId,
        summary:
            'Purchase $docNumber from ${supplier.name} • ${CurrencyUtils.format(purchase.totalCents)}',
      );
      return purchase;
    });
  }

  Future<void> _refreshPurchaseOrderStatus(String orderId) async {
    final items = await (_db.select(
      _db.purchaseOrderItems,
    )..where((i) => i.purchaseOrderId.equals(orderId))).get();
    final status = items.every((i) => i.receivedQuantity >= i.quantity)
        ? 'received'
        : items.any((i) => i.receivedQuantity > 0)
        ? 'partially_received'
        : 'open';
    await (_db.update(
      _db.purchaseOrders,
    )..where((o) => o.id.equals(orderId))).write(
      PurchaseOrdersCompanion(
        status: Value(status),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<List<Purchase>> getPurchases({
    String? supplierId,
    DateTime? from,
    DateTime? to,
    bool unpaidOnly = false,
    String? branchId,
  }) async {
    final query = _db.select(_db.purchases)
      ..orderBy([(p) => OrderingTerm.desc(p.invoiceDate)]);
    if (supplierId != null) {
      query.where((p) => p.supplierId.equals(supplierId));
    }
    if (from != null) {
      query.where((p) => p.invoiceDate.isBiggerOrEqualValue(from));
    }
    if (to != null) {
      query.where((p) => p.invoiceDate.isSmallerOrEqualValue(to));
    }
    var rows = await query.get();
    if (branchId != null) {
      rows = rows
          .where((p) => BranchConstants.resolve(p.branchId) == branchId)
          .toList();
    }
    if (unpaidOnly) {
      return rows.where((p) => p.totalCents > p.paidCents).toList();
    }
    return rows;
  }

  @override
  Future<Purchase?> getById(String id) => (_db.select(
    _db.purchases,
  )..where((p) => p.id.equals(id))).getSingleOrNull();

  @override
  Future<List<PurchaseItem>> getItems(String purchaseId) => (_db.select(
    _db.purchaseItems,
  )..where((i) => i.purchaseId.equals(purchaseId))).get();

  @override
  Future<int> getReturnableQuantity(String purchaseItemId) async {
    final item = await (_db.select(
      _db.purchaseItems,
    )..where((i) => i.id.equals(purchaseItemId))).getSingleOrNull();
    if (item == null) return 0;
    final returns = await (_db.select(
      _db.purchaseReturnItems,
    )..where((r) => r.purchaseItemId.equals(purchaseItemId))).get();
    final returned = returns.fold<int>(0, (sum, r) => sum + r.quantity);
    return item.quantity - returned;
  }

  @override
  Future<void> recordPurchasePayment({
    required String purchaseId,
    required int amountCents,
    required String mode,
    DateTime? date,
    String? reference,
    String? note,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  }) {
    if (amountCents <= 0) {
      throw ValidationException('Payment amount must be greater than zero');
    }
    return _db.transaction(() async {
      final purchase = await getById(purchaseId);
      if (purchase == null) throw DatabaseException('Purchase not found');
      await _db
          .into(_db.supplierPayments)
          .insert(
            SupplierPayment(
              id: _uuid.v4(),
              supplierId: purchase.supplierId,
              amountCents: amountCents,
              mode: mode,
              date: date ?? DateTime.now(),
              reference: reference,
              note: note ?? 'Purchase ${purchase.docNumber}',
              createdAt: DateTime.now(),
            ),
          );
      await (_db.update(
        _db.purchases,
      )..where((p) => p.id.equals(purchaseId))).write(
        PurchasesCompanion(
          paidCents: Value(purchase.paidCents + amountCents),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await ActivityLogger.record(
        _db,
        employeeId: employeeId,
        employeeName: employeeName,
        employeeRole: employeeRole,
        action: 'supplier.payment',
        entityType: 'purchase',
        entityId: purchaseId,
        summary:
            'Paid ${CurrencyUtils.format(amountCents)} against ${purchase.docNumber} ($mode)',
      );
    });
  }

  @override
  Future<PurchaseReturn> createPurchaseReturn({
    required String purchaseId,
    required List<PurchaseReturnLineInput> lines,
    String? reason,
    DateTime? date,
    String? notes,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  }) async {
    final purchase = await getById(purchaseId);
    if (purchase == null) throw DatabaseException('Purchase not found');
    if (lines.isEmpty) {
      throw ValidationException('Select at least one item to return');
    }
    final docNumber = await _docNumbers.nextDocumentNumber(
      docType: DocTypes.purchaseReturn,
    );
    final returnId = _uuid.v4();
    final now = DateTime.now();

    return _db.transaction(() async {
      var totalCents = 0;
      final prepared = <(PurchaseReturnLineInput, PurchaseItem, int)>[];
      for (final line in lines) {
        if (line.quantity <= 0) {
          throw ValidationException('Return quantity must be positive');
        }
        final item = await (_db.select(
          _db.purchaseItems,
        )..where((i) => i.id.equals(line.purchaseItemId))).getSingleOrNull();
        if (item == null || item.purchaseId != purchaseId) {
          throw ValidationException(
            'Return line does not belong to this purchase',
          );
        }
        final remaining = await getReturnableQuantity(item.id);
        if (line.quantity > remaining) {
          throw ValidationException(
            'Cannot return ${line.quantity} — only $remaining remaining '
            'for batch ${item.batchNumber}',
          );
        }
        // Pro-rata credit share of the line total.
        final credit = (item.lineTotalCents * line.quantity) ~/ item.quantity;
        totalCents += credit;
        prepared.add((line, item, credit));
      }

      final header = PurchaseReturn(
        id: returnId,
        docNumber: docNumber,
        purchaseId: purchaseId,
        supplierId: purchase.supplierId,
        returnDate: date ?? now,
        reason: reason,
        totalCents: totalCents,
        notes: notes,
        createdAt: now,
      );
      await _db.into(_db.purchaseReturns).insert(header);

      for (final (line, item, credit) in prepared) {
        final batch = item.batchId != null
            ? await (_db.select(
                _db.inventoryBatch,
              )..where((b) => b.id.equals(item.batchId!))).getSingleOrNull()
            : await _findBatch(item.medicineId, item.batchNumber);
        if (batch != null) {
          if (batch.quantity < line.quantity) {
            throw ValidationException(
              'Batch ${batch.batchNumber} has only ${batch.quantity} units — '
              'cannot return ${line.quantity}',
            );
          }
          await _db
              .update(_db.inventoryBatch)
              .replace(
                batch.copyWith(
                  quantity: batch.quantity - line.quantity,
                  updatedAt: now,
                ),
              );
          await _inventory.recordMovement(
            batchId: batch.id,
            medicineId: item.medicineId,
            type: StockMovementTypes.purchaseReturn,
            quantity: -line.quantity,
            referenceId: returnId,
            note: reason,
            createdAt: now,
          );
        }
        await _db
            .into(_db.purchaseReturnItems)
            .insert(
              PurchaseReturnItem(
                id: _uuid.v4(),
                purchaseReturnId: returnId,
                purchaseItemId: item.id,
                medicineId: item.medicineId,
                batchId: batch?.id,
                quantity: line.quantity,
                rateCents: item.rateCents,
                lineTotalCents: credit,
              ),
            );
      }

      final affected = prepared.map((p) => p.$2.medicineId).toSet();
      for (final medicineId in affected) {
        final medicine = await _getMedicine(medicineId);
        await _inventory.syncMedicineStock(medicine);
      }
      await ActivityLogger.record(
        _db,
        employeeId: employeeId,
        employeeName: employeeName,
        employeeRole: employeeRole,
        action: 'purchase.returned',
        entityType: 'purchase',
        entityId: returnId,
        summary:
            'Purchase return $docNumber (${purchase.docNumber}) • ${CurrencyUtils.format(totalCents)}',
        details: reason,
      );
      return header;
    });
  }

  @override
  Future<List<PendingPurchase>> getPendingPurchases() async {
    final purchases = await getPurchases(unpaidOnly: true);
    final suppliers = await _db.select(_db.suppliers).get();
    final names = {for (final s in suppliers) s.id: s.name};
    final pending = [
      for (final purchase in purchases)
        PendingPurchase(
          purchase: purchase,
          supplierName: names[purchase.supplierId] ?? 'Unknown supplier',
        ),
    ];
    pending.sort((a, b) {
      final aDue = a.purchase.dueDate;
      final bDue = b.purchase.dueDate;
      if (aDue == null && bDue == null) {
        return b.purchase.invoiceDate.compareTo(a.purchase.invoiceDate);
      }
      if (aDue == null) return 1;
      if (bDue == null) return -1;
      return aDue.compareTo(bDue);
    });
    return pending;
  }

  // --- Purchase orders -----------------------------------------------------

  @override
  Future<PurchaseOrder> createPurchaseOrder({
    required String supplierId,
    required List<PurchaseItemInput> items,
    DateTime? expectedDate,
    String? notes,
  }) async {
    final supplier = await _getSupplier(supplierId);
    if (items.isEmpty) {
      throw ValidationException('Add at least one item to the order');
    }
    for (final item in items) {
      final medicine = await _getMedicine(item.medicineId);
      if (item.quantity <= 0) {
        throw ValidationException(
          'Ordered quantity must be positive for ${medicine.name}',
        );
      }
    }
    final docNumber = await _docNumbers.nextDocumentNumber(
      docType: DocTypes.purchaseOrder,
    );
    final orderId = _uuid.v4();
    final now = DateTime.now();

    return _db.transaction(() async {
      final order = PurchaseOrder(
        id: orderId,
        docNumber: docNumber,
        supplierId: supplier.id,
        orderDate: now,
        expectedDate: expectedDate,
        status: 'open',
        notes: notes,
        createdAt: now,
        updatedAt: now,
      );
      await _db.into(_db.purchaseOrders).insert(order);
      for (final item in items) {
        await _db
            .into(_db.purchaseOrderItems)
            .insert(
              PurchaseOrderItem(
                id: _uuid.v4(),
                purchaseOrderId: orderId,
                medicineId: item.medicineId,
                quantity: item.quantity,
                receivedQuantity: 0,
                rateCents: item.rateCents,
                gstRate: item.gstRate,
              ),
            );
      }
      return order;
    });
  }

  @override
  Future<List<PurchaseOrder>> getPurchaseOrders() async {
    final rows = await (_db.select(
      _db.purchaseOrders,
    )..orderBy([(o) => OrderingTerm.desc(o.orderDate)])).get();
    return rows;
  }

  @override
  Future<List<PurchaseOrderItem>> getPurchaseOrderItems(String orderId) =>
      (_db.select(
        _db.purchaseOrderItems,
      )..where((i) => i.purchaseOrderId.equals(orderId))).get();

  @override
  Future<void> setAttachmentPath(String purchaseId, String? path) async {
    await (_db.update(
      _db.purchases,
    )..where((p) => p.id.equals(purchaseId))).write(
      PurchasesCompanion(
        attachmentPath: Value(path),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }
}
