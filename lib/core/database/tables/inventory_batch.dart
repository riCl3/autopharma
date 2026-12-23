import 'package:drift/drift.dart';

/// Inventory batch row. Stock is tracked at batch level: each batch holds the
/// available units of one medicine batch (identified by [batchNumber]).
class InventoryBatch extends Table {
  TextColumn get id => text()();
  TextColumn get branchId =>
      text().nullable().withDefault(const Constant('branch-main'))();
  TextColumn get medicineId => text()();
  TextColumn get batchNumber => text()();
  IntColumn get quantity => integer()();
  IntColumn get purchasePriceCents => integer().nullable()();
  IntColumn get sellingPriceCents => integer().nullable()();
  DateTimeColumn get expiryDate => dateTime().nullable()();
  DateTimeColumn get manufacturingDate => dateTime().nullable()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
