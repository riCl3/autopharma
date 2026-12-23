import 'package:drift/drift.dart';

/// Inter-branch stock transfer header (§3 & §14).
class StockTransfers extends Table {
  TextColumn get id => text()();
  TextColumn get transferNumber => text()();
  TextColumn get fromBranchId => text()();
  TextColumn get toBranchId => text()();
  TextColumn get status => text().withDefault(const Constant('completed'))();
  TextColumn get notes => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get employeeName => text().nullable()();
  DateTimeColumn get transferDate =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}

/// Line item moved from [sourceBatchId] into [destBatchId] during a transfer.
class StockTransferItems extends Table {
  TextColumn get id => text()();
  TextColumn get transferId => text()();
  TextColumn get medicineId => text()();
  TextColumn get sourceBatchId => text()();
  TextColumn get destBatchId => text()();
  TextColumn get batchNumber => text()();
  IntColumn get quantity => integer()();
  IntColumn get purchasePriceCents => integer().nullable()();
  IntColumn get sellingPriceCents => integer().nullable()();
  DateTimeColumn get expiryDate => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
