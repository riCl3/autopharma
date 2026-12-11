import 'package:drift/drift.dart';

/// Supplier master (plan S1). A supplier is money owed *to* them:
/// outstanding = opening balance + purchases − payments − purchase returns.
class Suppliers extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get contactPerson => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get address => text().nullable()();

  /// GSTIN as printed by the supplier (validated loosely, unique if set).
  TextColumn get gstin => text().nullable()();

  /// Maximum outstanding allowed, in paise; null = no limit configured.
  IntColumn get creditLimitCents => integer().nullable()();

  /// Standard payment terms in days (informational until P4 due dates).
  IntColumn get paymentTermsDays =>
      integer().withDefault(const Constant(30))();

  /// Amount owed to the supplier when the profile was created, in paise.
  IntColumn get openingBalanceCents =>
      integer().withDefault(const Constant(0))();

  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
