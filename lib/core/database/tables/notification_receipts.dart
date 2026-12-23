import 'package:drift/drift.dart';

/// Persists read/dismissed states for deterministic store alert keys (§12).
class NotificationReceipts extends Table {
  TextColumn get alertKey => text()();

  /// read | dismissed
  TextColumn get status => text().withDefault(const Constant('read'))();

  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {alertKey};
}
