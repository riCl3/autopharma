import 'package:drift/drift.dart';

/// Physical stock-count sessions (plan B4). A count starts as a `draft`
/// snapshot of system quantities; counted quantities are entered per line
/// and applying the count writes `physical_correction` adjustments.
class StockCounts extends Table {
  TextColumn get id => text()();
  TextColumn get status => text().withDefault(const Constant('draft'))();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get appliedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One batch line of a [StockCounts] session.
class StockCountLines extends Table {
  TextColumn get id => text()();
  TextColumn get stockCountId => text()();
  TextColumn get batchId => text()();
  TextColumn get medicineId => text()();

  /// Quantity the system believed in when the count was created.
  IntColumn get systemQuantity => integer()();

  /// Quantity entered by the user; null until counted.
  IntColumn get countedQuantity => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
