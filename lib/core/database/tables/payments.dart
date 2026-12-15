import 'package:drift/drift.dart';

/// Split payments recorded against a sale (plan SA2).
/// Modes: cash | upi | card | credit.
class Payments extends Table {
  TextColumn get id => text()();
  TextColumn get saleId => text()();
  TextColumn get mode => text().withDefault(const Constant('cash'))();
  IntColumn get amountCents => integer()();
  TextColumn get reference => text().nullable()();
  DateTimeColumn get date => dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
