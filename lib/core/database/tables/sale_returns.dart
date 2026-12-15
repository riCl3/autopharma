import 'package:drift/drift.dart';

/// Sale return / credit note header (plan SA8).
class SaleReturns extends Table {
  TextColumn get id => text()();
  TextColumn get docNumber => text()();
  TextColumn get saleId => text()();
  TextColumn get customerId => text().nullable()();
  DateTimeColumn get returnDate =>
      dateTime().clientDefault(() => DateTime.now())();
  TextColumn get reason => text().nullable()();

  /// cash | upi | card | credit
  TextColumn get refundMode => text().withDefault(const Constant('cash'))();

  /// Whether returned stock goes back to sellable batches.
  BoolColumn get restock => boolean().withDefault(const Constant(true))();

  /// Total credit (incl. tax), in paise.
  IntColumn get totalCents => integer().withDefault(const Constant(0))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}

/// One returned line, linked to the original sale item.
class SaleReturnItems extends Table {
  TextColumn get id => text()();
  TextColumn get saleReturnId => text()();
  IntColumn get saleItemId => integer()();
  TextColumn get medicineId => text()();
  TextColumn get batchId => text().nullable()();
  IntColumn get quantity => integer()();
  IntColumn get unitPriceCents => integer()();
  IntColumn get lineTotalCents => integer()();

  @override
  Set<Column> get primaryKey => {id};
}
