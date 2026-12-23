import 'package:drift/drift.dart';

/// Customers table.
class Customers extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get gstin => text().nullable()();

  /// Amount owed by the customer when the profile was created, in paise
  /// (positive = customer owes us; negative = advance/credit).
  IntColumn get openingBalanceCents =>
      integer().withDefault(const Constant(0))();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
