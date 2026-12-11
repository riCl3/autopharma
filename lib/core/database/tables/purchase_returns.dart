import 'package:drift/drift.dart';

/// Return of purchased stock to a supplier (plan P4): header.
class PurchaseReturns extends Table {
  TextColumn get id => text()();
  TextColumn get docNumber => text()();
  TextColumn get purchaseId => text()();
  TextColumn get supplierId => text()();
  DateTimeColumn get returnDate =>
      dateTime().clientDefault(() => DateTime.now())();
  TextColumn get reason => text().nullable()();

  /// Total credit due from the supplier, in paise.
  IntColumn get totalCents => integer().withDefault(const Constant(0))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}

/// One returned line, linked to the original purchase item.
class PurchaseReturnItems extends Table {
  TextColumn get id => text()();
  TextColumn get purchaseReturnId => text()();
  TextColumn get purchaseItemId => text()();
  TextColumn get medicineId => text()();
  TextColumn get batchId => text().nullable()();
  IntColumn get quantity => integer()();
  IntColumn get rateCents => integer()();
  IntColumn get lineTotalCents => integer()();

  @override
  Set<Column> get primaryKey => {id};
}
