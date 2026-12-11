import 'package:drift/drift.dart';

/// Sales (invoice header) table.
class Sales extends Table {
  TextColumn get id => text()();
  TextColumn get customerId => text().nullable()();
  IntColumn get totalCents => integer()();
  DateTimeColumn get saleDate =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
