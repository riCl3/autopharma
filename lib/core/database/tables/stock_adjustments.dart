import 'package:drift/drift.dart';

/// A persisted stock adjustment on a batch. [quantity] is the signed delta
/// applied to the batch (newQuantity - oldQuantity).
class StockAdjustments extends Table {
  TextColumn get id => text()();
  TextColumn get branchId =>
      text().nullable().withDefault(const Constant('branch-main'))();
  TextColumn get batchId => text()();
  IntColumn get quantity => integer()();
  TextColumn get reason => text()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
