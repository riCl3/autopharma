import 'package:drift/drift.dart';

/// Payments made to a supplier (plan S1/S5). Amounts are positive paise
/// recorded *against* the supplier payable.
class SupplierPayments extends Table {
  TextColumn get id => text()();
  TextColumn get supplierId => text()();
  IntColumn get amountCents => integer()();

  /// cash | upi | card | bank | cheque
  TextColumn get mode => text().withDefault(const Constant('cash'))();

  DateTimeColumn get date =>
      dateTime().clientDefault(() => DateTime.now())();
  TextColumn get reference => text().nullable()();
  TextColumn get note => text().nullable()();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
