import 'package:autopharma/core/database/app_database.dart';

/// Contract for customer data access.
abstract class CustomerRepository {
  Future<List<Customer>> getAll();
  Future<Customer?> getById(String id);
  Future<void> insert(Customer customer);
  Future<void> update(Customer customer);
  Future<void> delete(String id);
}

/// Drift-backed implementation.
class CustomerRepositoryImpl implements CustomerRepository {
  final AppDatabase _db;
  CustomerRepositoryImpl(this._db);

  @override
  Future<List<Customer>> getAll() => _db.select(_db.customers).get();

  @override
  Future<Customer?> getById(String id) =>
      (_db.select(_db.customers)..where((c) => c.id.equals(id))).getSingleOrNull();

  @override
  Future<void> insert(Customer customer) => _db.into(_db.customers).insert(customer);

  @override
  Future<void> update(Customer customer) => _db.update(_db.customers).replace(customer);

  @override
  Future<void> delete(String id) =>
      (_db.delete(_db.customers)..where((c) => c.id.equals(id))).go();
}
