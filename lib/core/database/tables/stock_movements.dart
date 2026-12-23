import 'package:drift/drift.dart';

/// Signed stock movement ledger (plan B2). Every quantity change on a batch
/// (opening stock, sale, adjustment, physical correction, purchase, return)
/// appends one row inside the same transaction as the change itself, so
/// batch quantities can always be reconciled against this history.
class StockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get branchId =>
      text().nullable().withDefault(const Constant('branch-main'))();

  TextColumn get batchId => text()();
  TextColumn get medicineId => text()();

  /// One of: opening, purchase, sale, sale_return, purchase_return,
  /// adjustment, physical_correction, transfer.
  TextColumn get type => text()();

  /// Signed quantity delta applied to the batch.
  IntColumn get quantity => integer()();

  /// Optional originating document (sale/purchase/adjustment id).
  TextColumn get referenceId => text().nullable()();

  TextColumn get note => text().nullable()();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
