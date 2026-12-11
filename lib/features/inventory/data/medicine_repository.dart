import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';

/// Contract for medicine (inventory) data access. UI never touches the DB directly.
abstract class MedicineRepository {
  Future<List<Medicine>> getAll();
  Future<Medicine?> getById(String id);
  Future<void> insert(Medicine medicine);
  Future<void> update(Medicine medicine);
  Future<void> delete(String id);
  Future<List<Medicine>> getLowStock();
  Future<void> decrementStock(String medicineId, int quantity);
}

/// Drift-backed implementation.
class MedicineRepositoryImpl implements MedicineRepository {
  final AppDatabase _db;
  MedicineRepositoryImpl(this._db);

  @override
  Future<List<Medicine>> getAll() => _db.select(_db.medicines).get();

  @override
  Future<Medicine?> getById(String id) => (_db.select(
    _db.medicines,
  )..where((m) => m.id.equals(id))).getSingleOrNull();

  @override
  Future<void> insert(Medicine medicine) =>
      _db.into(_db.medicines).insert(medicine);

  @override
  Future<void> update(Medicine medicine) =>
      _db.update(_db.medicines).replace(medicine);

  @override
  Future<void> delete(String id) =>
      (_db.delete(_db.medicines)..where((m) => m.id.equals(id))).go();

  @override
  Future<List<Medicine>> getLowStock() async {
    final all = await getAll();
    return all.where((m) => m.stock <= m.lowStockThreshold).toList();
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
