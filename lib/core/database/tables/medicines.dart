import 'package:drift/drift.dart';

/// Medicines (inventory) table.
class Medicines extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get sku => text().nullable()();
  IntColumn get priceCents => integer()();
  IntColumn get stock => integer()();
  IntColumn get lowStockThreshold => integer().withDefault(const Constant(10))();
  DateTimeColumn get createdAt => dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get updatedAt => dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
