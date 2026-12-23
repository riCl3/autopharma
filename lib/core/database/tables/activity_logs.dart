import 'package:drift/drift.dart';

/// Accountability log for sales, returns, purchases, stock adjustments,
/// employee/access changes, settings updates, and sign-in events (§11).
class ActivityLogs extends Table {
  TextColumn get id => text()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get employeeName => text()();
  TextColumn get employeeRole => text().nullable()();

  /// e.g. sale.created, sale.voided, sale.returned, purchase.created,
  /// purchase.returned, stock.adjusted, stock.counted, employee.created, auth.login
  TextColumn get action => text()();

  /// sale | purchase | inventory | employee | settings | auth
  TextColumn get entityType => text()();
  TextColumn get entityId => text().nullable()();

  TextColumn get summary => text()();
  TextColumn get details => text().nullable()();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
