import 'package:drift/drift.dart';

/// Purchase order header (plan P4): an intention to buy, received against
/// over time. Status: open | partially_received | received | cancelled.
class PurchaseOrders extends Table {
  TextColumn get id => text()();
  TextColumn get docNumber => text()();
  TextColumn get supplierId => text()();
  DateTimeColumn get orderDate =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get expectedDate => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('open'))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}

/// One ordered line; [receivedQuantity] grows as GRNs/purchases land.
class PurchaseOrderItems extends Table {
  TextColumn get id => text()();
  TextColumn get purchaseOrderId => text()();
  TextColumn get medicineId => text()();
  IntColumn get quantity => integer()();
  IntColumn get receivedQuantity => integer().withDefault(const Constant(0))();
  IntColumn get rateCents => integer().nullable()();
  IntColumn get gstRate => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
