import 'package:drift/drift.dart';

/// Payments received from a customer against their credit/due balance.
/// Amounts are positive paise reducing what the customer owes.
class CustomerPayments extends Table {
  TextColumn get id => text()();
  TextColumn get customerId => text()();
  IntColumn get amountCents => integer()();

  /// cash | upi | card | bank | cheque
  TextColumn get mode => text().withDefault(const Constant('cash'))();

  DateTimeColumn get date => dateTime().clientDefault(() => DateTime.now())();
  TextColumn get reference => text().nullable()();
  TextColumn get note => text().nullable()();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
