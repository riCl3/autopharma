import 'package:uuid/uuid.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

/// Contract for inventory data access. All inventory reads and writes go
/// through here — the UI never touches the database directly.
abstract class InventoryRepository {
  Future<List<Medicine>> getMedicines();

  Future<List<InventoryBatchData>> getBatches();

  Future<List<StockAdjustment>> getAdjustments();

  /// Medicines aggregated with their batches.
  Future<List<InventoryItem>> getInventoryItems();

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
  });

  /// Removes [quantity] usable units from a medicine's batches (FEFO).
  /// Expired batches are skipped and never sold. Throws [ValidationException]
  /// when usable stock is insufficient.
  Future<void> decrementUsableStock(String medicineId, int quantity);
}

/// Drift-backed implementation.
class InventoryRepositoryImpl implements InventoryRepository {
  InventoryRepositoryImpl(this._db);

  final AppDatabase _db;
  final _uuid = const Uuid();

  @override
  Future<List<Medicine>> getMedicines() => _db.select(_db.medicines).get();

  @override
  Future<List<InventoryBatchData>> getBatches() async {
    final batches = await _db.select(_db.inventoryBatch).get();
    batches.sort((a, b) {
      final byMedicine = a.medicineId.compareTo(b.medicineId);
      if (byMedicine != 0) return byMedicine;
      return a.batchNumber.compareTo(b.batchNumber);
    });
    return batches;
  }

  @override
  Future<List<StockAdjustment>> getAdjustments() async {
    final adjustments = await _db.select(_db.stockAdjustments).get();
    adjustments.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return adjustments;
  }

  @override
  Future<List<InventoryItem>> getInventoryItems() async {
    final medicines = await getMedicines();
    final batches = await getBatches();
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

  @override
  Future<void> adjustStock({
    required String batchId,
    required StockAdjustmentReason reason,
    required int input,
  }) async {
    final batch = await _getBatch(batchId);
    if (batch == null) throw DatabaseException('Batch not found');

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
      await _db
          .update(_db.inventoryBatch)
          .replace(
            batch.copyWith(quantity: newQuantity, updatedAt: DateTime.now()),
          );
      await _db
          .into(_db.stockAdjustments)
          .insert(
            StockAdjustment(
              id: _uuid.v4(),
              batchId: batchId,
              quantity: delta,
              reason: reason.dbValue,
              createdAt: DateTime.now(),
            ),
          );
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
  Future<void> decrementUsableStock(String medicineId, int quantity) async {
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
      remaining -= take;
    }

    await syncMedicineStock(medicine);
  }
}
