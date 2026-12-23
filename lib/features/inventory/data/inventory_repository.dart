import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/employees/data/activity_logger.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

/// Stock movement types persisted in the ledger (plan B2).
abstract final class StockMovementTypes {
  static const String opening = 'opening';
  static const String purchase = 'purchase';
  static const String sale = 'sale';
  static const String saleReturn = 'sale_return';
  static const String purchaseReturn = 'purchase_return';
  static const String adjustment = 'adjustment';
  static const String physicalCorrection = 'physical_correction';
  static const String transfer = 'transfer';
}

/// Contract for inventory data access. All inventory reads and writes go
/// through here — the UI never touches the database directly.
abstract class InventoryRepository {
  Future<List<Medicine>> getMedicines();

  Future<List<InventoryBatchData>> getBatches({String? branchId});

  Future<List<StockAdjustment>> getAdjustments({String? branchId});

  /// Medicines aggregated with their batches.
  Future<List<InventoryItem>> getInventoryItems({String? branchId});

  /// Applies a persisted stock adjustment to a batch.
  ///
  /// [input] semantics depend on [reason]:
  /// - [StockAdjustmentReason.damaged] / [StockAdjustmentReason.expired]:
  ///   units to remove from the batch.
  /// - [StockAdjustmentReason.correction]: the new total quantity.
  /// - [StockAdjustmentReason.other]: a signed delta (negative removes).
  ///
  /// The resulting batch quantity is never negative.
  Future<void> adjustStock({
    required String batchId,
    required StockAdjustmentReason reason,
    required int input,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  });

  /// Removes [quantity] usable units from a medicine's batches (FEFO).
  /// Expired batches are skipped and never sold. Throws [ValidationException]
  /// when usable stock is insufficient.
  Future<void> decrementUsableStock(
    String medicineId,
    int quantity, {
    String? referenceId,
  });

  /// Creates a batch (plan B1) and records an `opening` movement.
  /// Validates quantity/prices ≥ 0 and manufacturing date before expiry.
  Future<InventoryBatchData> createBatch({
    required String medicineId,
    required String batchNumber,
    required int quantity,
    int? purchasePriceCents,
    int? sellingPriceCents,
    DateTime? manufacturingDate,
    DateTime? expiryDate,
    String branchId = BranchConstants.mainBranchId,
  });

  /// Updates batch fields (plan B1). A quantity change records an
  /// `adjustment` movement for the delta.
  Future<void> updateBatch(InventoryBatchData batch);

  /// Chronological movement history for one batch (plan B2/B3).
  Future<List<StockMovement>> getBatchMovements(String batchId);

  /// Most recent movements across all batches, newest first (plan B5).
  Future<List<StockMovement>> getRecentMovements({int limit = 100});

  /// Units sold (sale movements) on/after [since] (plan B5 outgoing).
  Future<int> getOutgoingUnitsSince(DateTime since);

  /// Remaining units on open/partially-received purchase orders.
  Future<int> getIncomingOrderedUnits();

  // --- Physical stock count (plan B4) ------------------------------------

  /// Returns the current draft count, creating one from live batch
  /// quantities when none exists.
  Future<StockCount> createOrGetDraftStockCount();

  Future<List<StockCountLine>> getStockCountLines(String stockCountId);

  /// Persists one counted quantity on a draft line.
  Future<void> setCountedQuantity(String lineId, int? countedQuantity);

  /// Applies a draft count: every variance writes a batch update, a
  /// `physical_correction` movement, and a stock adjustment; medicine
  /// stock totals are re-synced. Returns the number of corrected lines.
  Future<int> applyStockCount(
    String stockCountId, {
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  });
}

/// Drift-backed implementation.
class InventoryRepositoryImpl implements InventoryRepository {
  InventoryRepositoryImpl(this._db);

  final AppDatabase _db;
  final _uuid = const Uuid();

  @override
  Future<List<Medicine>> getMedicines() =>
      (_db.select(_db.medicines)..where((m) => m.isActive.equals(true))).get();

  @override
  Future<List<InventoryBatchData>> getBatches({String? branchId}) async {
    final batches = await _db.select(_db.inventoryBatch).get();
    final filtered = branchId == null
        ? batches
        : batches
              .where((b) => BranchConstants.resolve(b.branchId) == branchId)
              .toList();
    filtered.sort((a, b) {
      final byMedicine = a.medicineId.compareTo(b.medicineId);
      if (byMedicine != 0) return byMedicine;
      return a.batchNumber.compareTo(b.batchNumber);
    });
    return filtered;
  }

  @override
  Future<List<StockAdjustment>> getAdjustments({String? branchId}) async {
    final adjustments = await _db.select(_db.stockAdjustments).get();
    final filtered = branchId == null
        ? adjustments
        : adjustments
              .where((a) => BranchConstants.resolve(a.branchId) == branchId)
              .toList();
    filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return filtered;
  }

  @override
  Future<List<InventoryItem>> getInventoryItems({String? branchId}) async {
    final medicines = await getMedicines();
    final batches = await getBatches(branchId: branchId);
    final byMedicine = <String, List<InventoryBatchData>>{};
    for (final batch in batches) {
      byMedicine.putIfAbsent(batch.medicineId, () => []).add(batch);
    }
    return medicines
        .map(
          (medicine) => InventoryItem(
            medicine: medicine,
            batches: byMedicine[medicine.id] ?? const <InventoryBatchData>[],
          ),
        )
        .toList();
  }

  Future<Medicine?> _getMedicine(String id) => (_db.select(
    _db.medicines,
  )..where((m) => m.id.equals(id))).getSingleOrNull();

  Future<InventoryBatchData?> _getBatch(String id) => (_db.select(
    _db.inventoryBatch,
  )..where((b) => b.id.equals(id))).getSingleOrNull();

  /// Appends one ledger row. Callers invoke this inside the same
  /// transaction as the quantity change it describes (plan B2).
  Future<void> recordMovement({
    required String batchId,
    required String medicineId,
    required String type,
    required int quantity,
    String? referenceId,
    String? note,
    DateTime? createdAt,
    String branchId = BranchConstants.mainBranchId,
  }) async {
    await _db
        .into(_db.stockMovements)
        .insert(
          StockMovement(
            id: _uuid.v4(),
            branchId: branchId,
            batchId: batchId,
            medicineId: medicineId,
            type: type,
            quantity: quantity,
            referenceId: referenceId,
            note: note,
            createdAt: createdAt ?? DateTime.now(),
          ),
        );
  }

  @override
  Future<void> adjustStock({
    required String batchId,
    required StockAdjustmentReason reason,
    required int input,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  }) {
    return _db.transaction(() async {
      return _adjustStockInTransaction(
        batchId: batchId,
        reason: reason,
        input: input,
        employeeId: employeeId,
        employeeName: employeeName,
        employeeRole: employeeRole,
      );
    });
  }

  Future<void> _adjustStockInTransaction({
    required String batchId,
    required StockAdjustmentReason reason,
    required int input,
    String movementType = StockMovementTypes.adjustment,
    String? movementNote,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
    bool writeAuditLog = true,
  }) async {
    final batch = await _getBatch(batchId);
    if (batch == null) throw DatabaseException('Batch not found');

    // Hardening (plan B6): expired batches may only be written off with the
    // `expired` reason. Any other adjustment (add stock, correction,
    // damaged) into an expired batch would resurrect unsellable stock.
    if (isBatchExpired(batch.expiryDate) &&
        reason != StockAdjustmentReason.expired) {
      // A physical count may still correct an expired batch downwards.
      final downwardCorrection =
          movementType == StockMovementTypes.physicalCorrection &&
          reason == StockAdjustmentReason.correction &&
          input <= batch.quantity;
      if (!downwardCorrection) {
        throw ValidationException(
          'Batch ${batch.batchNumber} is expired and cannot be sold. '
          'Use the Expired reason to write it off.',
        );
      }
    }

    final int newQuantity;
    switch (reason) {
      case StockAdjustmentReason.damaged:
      case StockAdjustmentReason.expired:
        if (input < 0) {
          throw ValidationException('Quantity cannot be negative');
        }
        if (input > batch.quantity) {
          throw ValidationException(
            'Cannot remove more than the batch contains (${batch.quantity})',
          );
        }
        newQuantity = batch.quantity - input;
      case StockAdjustmentReason.correction:
        if (input < 0) {
          throw ValidationException('Quantity cannot be negative');
        }
        newQuantity = input;
      case StockAdjustmentReason.other:
        newQuantity = batch.quantity + input;
        if (newQuantity < 0) {
          throw ValidationException(
            'Adjustment would result in negative stock',
          );
        }
    }

    final delta = newQuantity - batch.quantity;
    if (delta != 0) {
      final adjustmentId = _uuid.v4();
      await _db
          .update(_db.inventoryBatch)
          .replace(
            batch.copyWith(quantity: newQuantity, updatedAt: DateTime.now()),
          );
      await _db
          .into(_db.stockAdjustments)
          .insert(
            StockAdjustment(
              id: adjustmentId,
              branchId: BranchConstants.resolve(batch.branchId),
              batchId: batchId,
              quantity: delta,
              reason: reason.dbValue,
              createdAt: DateTime.now(),
            ),
          );
      await recordMovement(
        batchId: batch.id,
        medicineId: batch.medicineId,
        type: movementType,
        quantity: delta,
        referenceId: adjustmentId,
        note: movementNote ?? reason.label,
        branchId: BranchConstants.resolve(batch.branchId),
      );
      if (writeAuditLog) {
        await ActivityLogger.record(
          _db,
          employeeId: employeeId,
          employeeName: employeeName,
          employeeRole: employeeRole,
          action: 'stock.adjusted',
          entityType: 'inventory',
          entityId: adjustmentId,
          summary:
              'Adjusted batch ${batch.batchNumber} by ${delta > 0 ? '+$delta' : '$delta'} (${reason.label})',
        );
      }
    }

    final medicine = await _getMedicine(batch.medicineId);
    if (medicine != null) await syncMedicineStock(medicine);
  }

  /// Keeps `medicines.stock` equal to the usable (non-expired) batch total so
  /// existing sale logic always sees sellable stock.
  Future<void> syncMedicineStock(Medicine medicine) async {
    final batches = await (_db.select(
      _db.inventoryBatch,
    )..where((b) => b.medicineId.equals(medicine.id))).get();
    final usable = batches.fold<int>(0, (sum, b) => sum + usableQuantity(b));
    await _db
        .update(_db.medicines)
        .replace(medicine.copyWith(stock: usable, updatedAt: DateTime.now()));
  }

  @override
  Future<void> decrementUsableStock(
    String medicineId,
    int quantity, {
    String? referenceId,
  }) {
    return _db.transaction(() async {
      return _decrementUsableStockInTransaction(
        medicineId,
        quantity,
        referenceId: referenceId,
      );
    });
  }

  Future<void> _decrementUsableStockInTransaction(
    String medicineId,
    int quantity, {
    String? referenceId,
  }) async {
    if (quantity < 0) throw ValidationException('Quantity cannot be negative');
    final medicine = await _getMedicine(medicineId);
    if (medicine == null) throw DatabaseException('Medicine not found');
    if (quantity == 0) return;

    final batches = await (_db.select(
      _db.inventoryBatch,
    )..where((b) => b.medicineId.equals(medicineId))).get();
    final usableBatches =
        batches.where((b) => !isBatchExpired(b.expiryDate)).toList()
          ..sort((a, b) {
            final aExpiry = a.expiryDate ?? DateTime(9999);
            final bExpiry = b.expiryDate ?? DateTime(9999);
            return aExpiry.compareTo(bExpiry);
          });

    final available = usableBatches.fold<int>(0, (sum, b) => sum + b.quantity);
    if (available < quantity) {
      throw ValidationException(
        'Insufficient usable stock for ${medicine.name} ($available available)',
      );
    }

    var remaining = quantity;
    for (final batch in usableBatches) {
      if (remaining <= 0) break;
      final take = remaining < batch.quantity ? remaining : batch.quantity;
      if (take <= 0) continue;
      await _db
          .update(_db.inventoryBatch)
          .replace(
            batch.copyWith(
              quantity: batch.quantity - take,
              updatedAt: DateTime.now(),
            ),
          );
      await recordMovement(
        batchId: batch.id,
        medicineId: medicineId,
        type: StockMovementTypes.sale,
        quantity: -take,
        referenceId: referenceId,
      );
      remaining -= take;
    }

    await syncMedicineStock(medicine);
  }

  // --- Batch CRUD (plan B1) ------------------------------------------------

  void _validateBatchFields({
    required String batchNumber,
    required int quantity,
    int? purchasePriceCents,
    int? sellingPriceCents,
    DateTime? manufacturingDate,
    DateTime? expiryDate,
  }) {
    if (batchNumber.trim().isEmpty) {
      throw ValidationException('Batch number is required');
    }
    if (quantity < 0) {
      throw ValidationException('Quantity cannot be negative');
    }
    if ((purchasePriceCents ?? 0) < 0) {
      throw ValidationException('Purchase price cannot be negative');
    }
    if ((sellingPriceCents ?? 0) < 0) {
      throw ValidationException('Selling price cannot be negative');
    }
    if (manufacturingDate != null &&
        expiryDate != null &&
        !manufacturingDate.isBefore(expiryDate)) {
      throw ValidationException(
        'Manufacturing date must be before the expiry date',
      );
    }
  }

  @override
  Future<InventoryBatchData> createBatch({
    required String medicineId,
    required String batchNumber,
    required int quantity,
    int? purchasePriceCents,
    int? sellingPriceCents,
    DateTime? manufacturingDate,
    DateTime? expiryDate,
    String branchId = BranchConstants.mainBranchId,
  }) {
    _validateBatchFields(
      batchNumber: batchNumber,
      quantity: quantity,
      purchasePriceCents: purchasePriceCents,
      sellingPriceCents: sellingPriceCents,
      manufacturingDate: manufacturingDate,
      expiryDate: expiryDate,
    );
    return _db.transaction(() async {
      final medicine = await _getMedicine(medicineId);
      if (medicine == null) throw DatabaseException('Medicine not found');
      final now = DateTime.now();
      final resolvedBranch = BranchConstants.resolve(branchId);
      final batch = InventoryBatchData(
        id: _uuid.v4(),
        branchId: resolvedBranch,
        medicineId: medicineId,
        batchNumber: batchNumber.trim(),
        quantity: quantity,
        purchasePriceCents: purchasePriceCents,
        sellingPriceCents: sellingPriceCents,
        manufacturingDate: manufacturingDate,
        expiryDate: expiryDate,
        createdAt: now,
        updatedAt: now,
      );
      await _db.into(_db.inventoryBatch).insert(batch);
      if (quantity != 0) {
        await recordMovement(
          batchId: batch.id,
          medicineId: medicineId,
          type: StockMovementTypes.opening,
          quantity: quantity,
          createdAt: now,
          branchId: resolvedBranch,
        );
      }
      await syncMedicineStock(medicine);
      return batch;
    });
  }

  @override
  Future<void> updateBatch(InventoryBatchData batch) {
    _validateBatchFields(
      batchNumber: batch.batchNumber,
      quantity: batch.quantity,
      purchasePriceCents: batch.purchasePriceCents,
      sellingPriceCents: batch.sellingPriceCents,
      manufacturingDate: batch.manufacturingDate,
      expiryDate: batch.expiryDate,
    );
    return _db.transaction(() async {
      final existing = await _getBatch(batch.id);
      if (existing == null) throw DatabaseException('Batch not found');
      await _db
          .update(_db.inventoryBatch)
          .replace(batch.copyWith(updatedAt: DateTime.now()));
      final delta = batch.quantity - existing.quantity;
      if (delta != 0) {
        await recordMovement(
          batchId: batch.id,
          medicineId: batch.medicineId,
          type: StockMovementTypes.adjustment,
          quantity: delta,
          note: 'Batch edited',
        );
      }
      final medicine = await _getMedicine(batch.medicineId);
      if (medicine != null) await syncMedicineStock(medicine);
    });
  }

  // --- Movement queries (plan B2/B3/B5) ------------------------------------

  @override
  Future<List<StockMovement>> getBatchMovements(String batchId) async {
    final rows =
        await (_db.select(_db.stockMovements)
              ..where((m) => m.batchId.equals(batchId))
              ..orderBy([(m) => OrderingTerm.asc(m.createdAt)]))
            .get();
    return rows;
  }

  @override
  Future<List<StockMovement>> getRecentMovements({int limit = 100}) async {
    final rows =
        await (_db.select(_db.stockMovements)
              ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
              ..limit(limit))
            .get();
    return rows;
  }

  @override
  Future<int> getOutgoingUnitsSince(DateTime since) async {
    final rows =
        await (_db.select(_db.stockMovements)..where(
              (m) =>
                  m.type.equals(StockMovementTypes.sale) &
                  m.createdAt.isBiggerOrEqualValue(since),
            ))
            .get();
    return rows.fold<int>(0, (sum, m) => sum - m.quantity);
  }

  @override
  Future<int> getIncomingOrderedUnits() async {
    final openOrders = await (_db.select(_db.purchaseOrders)
          ..where(
            (o) =>
                o.status.equals('open') |
                o.status.equals('partially_received'),
          ))
        .get();
    if (openOrders.isEmpty) return 0;
    final openIds = openOrders.map((o) => o.id).toSet();
    final items = await (_db.select(
      _db.purchaseOrderItems,
    )..where((i) => i.purchaseOrderId.isIn(openIds))).get();
    return items.fold<int>(0, (sum, item) {
      final remaining = item.quantity - item.receivedQuantity;
      return sum + (remaining > 0 ? remaining : 0);
    });
  }

  // --- Physical stock count (plan B4) --------------------------------------

  @override
  Future<StockCount> createOrGetDraftStockCount() async {
    final drafts =
        await (_db.select(_db.stockCounts)
              ..where((c) => c.status.equals('draft'))
              ..orderBy([(c) => OrderingTerm.desc(c.createdAt)])
              ..limit(1))
            .get();
    if (drafts.isNotEmpty) return drafts.single;

    return _db.transaction(() async {
      final countId = _uuid.v4();
      final count = StockCount(
        id: countId,
        status: 'draft',
        createdAt: DateTime.now(),
      );
      await _db.into(_db.stockCounts).insert(count);
      final batches = await getBatches();
      for (final batch in batches) {
        await _db
            .into(_db.stockCountLines)
            .insert(
              StockCountLine(
                id: _uuid.v4(),
                stockCountId: countId,
                batchId: batch.id,
                medicineId: batch.medicineId,
                systemQuantity: batch.quantity,
              ),
            );
      }
      return count;
    });
  }

  @override
  Future<List<StockCountLine>> getStockCountLines(String stockCountId) async {
    final rows = await (_db.select(
      _db.stockCountLines,
    )..where((l) => l.stockCountId.equals(stockCountId))).get();
    rows.sort((a, b) => a.batchId.compareTo(b.batchId));
    return rows;
  }

  @override
  Future<void> setCountedQuantity(String lineId, int? countedQuantity) async {
    if (countedQuantity != null && countedQuantity < 0) {
      throw ValidationException('Counted quantity cannot be negative');
    }
    await (_db.update(
      _db.stockCountLines,
    )..where((l) => l.id.equals(lineId))).write(
      StockCountLinesCompanion(countedQuantity: Value(countedQuantity)),
    );
  }

  @override
  Future<int> applyStockCount(
    String stockCountId, {
    String? employeeId,
    String? employeeName,
    String? employeeRole,
  }) {
    return _db.transaction(() async {
      final counts = await (_db.select(
        _db.stockCounts,
      )..where((c) => c.id.equals(stockCountId))).get();
      if (counts.isEmpty) throw DatabaseException('Stock count not found');
      if (counts.single.status != 'draft') {
        throw ValidationException('Stock count already applied');
      }
      final lines = await getStockCountLines(stockCountId);
      var corrected = 0;
      for (final line in lines) {
        final counted = line.countedQuantity;
        if (counted == null || counted == line.systemQuantity) continue;
        // Correction semantics: input is the new total quantity. Expired
        // batches may still be corrected downward to a write-off count;
        // _adjustStockInTransaction guards resurrection via the reason.
        await _adjustStockInTransaction(
          batchId: line.batchId,
          reason: StockAdjustmentReason.correction,
          input: counted,
          movementType: StockMovementTypes.physicalCorrection,
          movementNote: 'Physical stock count',
          writeAuditLog: false,
        );
        corrected++;
      }
      await (_db.update(
        _db.stockCounts,
      )..where((c) => c.id.equals(stockCountId))).write(
        StockCountsCompanion(
          status: const Value('applied'),
          appliedAt: Value(DateTime.now()),
        ),
      );
      await ActivityLogger.record(
        _db,
        employeeId: employeeId,
        employeeName: employeeName,
        employeeRole: employeeRole,
        action: 'stock.counted',
        entityType: 'inventory',
        entityId: stockCountId,
        summary: 'Applied physical stock count ($corrected batch corrections)',
      );
      return corrected;
    });
  }
}
