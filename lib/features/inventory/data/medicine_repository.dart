import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/domain/barcode_utils.dart';

/// Contract for medicine (product master) data access. UI never touches the
/// DB directly.
abstract class MedicineRepository {
  Future<List<Medicine>> getAll({bool includeInactive = true});
  Future<Medicine?> getById(String id);
  Future<Medicine?> getByBarcode(String barcode);
  Future<bool> barcodeExists(String barcode, {String? excludeId});
  Future<void> insert(Medicine medicine);
  Future<void> update(Medicine medicine);
  Future<void> setActive(String id, bool active);
  Future<void> delete(String id);
  Future<List<Medicine>> getLowStock();
  Future<void> decrementStock(String medicineId, int quantity);
}

/// Drift-backed implementation.
class MedicineRepositoryImpl implements MedicineRepository {
  final AppDatabase _db;
  final _uuid = const Uuid();

  MedicineRepositoryImpl(this._db);

  @override
  Future<List<Medicine>> getAll({bool includeInactive = true}) async {
    final query = _db.select(_db.medicines);
    if (!includeInactive) {
      query.where((m) => m.isActive.equals(true));
    }
    query.orderBy([(m) => OrderingTerm.asc(m.name)]);
    return query.get();
  }

  @override
  Future<Medicine?> getById(String id) => (_db.select(
    _db.medicines,
  )..where((m) => m.id.equals(id))).getSingleOrNull();

  /// Barcode lookup for QR/barcode scanning (exact match after trim).
  /// Returns inactive medicines too — callers decide how to handle them.
  @override
  Future<Medicine?> getByBarcode(String barcode) async {
    final normalized = BarcodeUtils.normalize(barcode);
    if (normalized == null) return null;
    final rows = await (_db.select(
      _db.medicines,
    )..where((m) => m.barcode.equals(normalized))).get();
    return rows.firstOrNull;
  }

  @override
  Future<bool> barcodeExists(String barcode, {String? excludeId}) async {
    final normalized = BarcodeUtils.normalize(barcode);
    if (normalized == null) return false;
    final rows = await (_db.select(
      _db.medicines,
    )..where((m) => m.barcode.equals(normalized))).get();
    return rows.any((m) => m.id != excludeId);
  }

  /// Inserts a medicine. A non-zero [Medicine.stock] is recorded as an opening
  /// batch inside the same transaction, so batch-level inventory starts
  /// consistent with the product master.
  @override
  Future<void> insert(Medicine medicine) {
    return _db.transaction(() async {
      await _db.into(_db.medicines).insert(medicine);
      if (medicine.stock > 0) {
        final now = DateTime.now();
        final batchId = _uuid.v4();
        await _db
            .into(_db.inventoryBatch)
            .insert(
              InventoryBatchData(
                id: batchId,
                medicineId: medicine.id,
                batchNumber: 'OPEN-${_uuid.v4().substring(0, 6).toUpperCase()}',
                quantity: medicine.stock,
                purchasePriceCents: medicine.purchasePriceCents,
                sellingPriceCents: medicine.sellPriceCents,
                expiryDate: null,
                createdAt: now,
                updatedAt: now,
              ),
            );
        // Opening-stock ledger entry in the same transaction (plan B2).
        await _db
            .into(_db.stockMovements)
            .insert(
              StockMovement(
                id: _uuid.v4(),
                batchId: batchId,
                medicineId: medicine.id,
                type: StockMovementTypes.opening,
                quantity: medicine.stock,
                createdAt: now,
              ),
            );
      }
    });
  }

  @override
  Future<void> update(Medicine medicine) =>
      _db.update(_db.medicines).replace(medicine);

  @override
  Future<void> setActive(String id, bool active) async {
    await (_db.update(_db.medicines)..where((m) => m.id.equals(id))).write(
      MedicinesCompanion(
        isActive: Value(active),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<void> delete(String id) =>
      (_db.delete(_db.medicines)..where((m) => m.id.equals(id))).go();

  @override
  Future<List<Medicine>> getLowStock() async {
    final all = await getAll(includeInactive: false);
    return all.where((m) => m.stock <= m.minStockLevel).toList();
  }

  @override
  Future<void> decrementStock(String medicineId, int quantity) async {
    // Decrements usable (non-expired) batch stock: expired batches are never
    // sold, and medicines.stock is kept in sync with total usable stock.
    await InventoryRepositoryImpl(
      _db,
    ).decrementUsableStock(medicineId, quantity);
  }
}
