import 'package:autopharma/core/database/app_database.dart';

/// Contract for sales data access.
abstract class SaleRepository {
  Future<List<Sale>> getAll();
  Future<Sale?> getById(String id);
  Future<List<SaleItem>> getItems(String saleId);
  Future<List<SaleItem>> getAllItems();
  Future<void> insertSale(Sale sale);
  Future<void> insertItems(List<SaleItem> items);
}

/// Drift-backed implementation.
class SaleRepositoryImpl implements SaleRepository {
  final AppDatabase _db;
  SaleRepositoryImpl(this._db);

  @override
  Future<List<Sale>> getAll() => _db
      .select(_db.sales)
      .get()
      .then((list) => list..sort((a, b) => b.saleDate.compareTo(a.saleDate)));

  @override
  Future<Sale?> getById(String id) =>
      (_db.select(_db.sales)..where((s) => s.id.equals(id))).getSingleOrNull();

  @override
  Future<List<SaleItem>> getItems(String saleId) =>
      (_db.select(_db.saleItems)..where((i) => i.saleId.equals(saleId))).get();

  @override
  Future<List<SaleItem>> getAllItems() => _db.select(_db.saleItems).get();

  @override
  Future<void> insertSale(Sale sale) => _db.into(_db.sales).insert(sale);

  @override
  Future<void> insertItems(List<SaleItem> items) =>
      Future.wait(items.map(_db.into(_db.saleItems).insert));
}
