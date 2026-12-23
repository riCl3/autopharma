import 'package:drift/drift.dart';

/// Purchase invoice header (plan P4). Money in paise; rates are
/// GST-exclusive (plan A1), totals built by `GstUtils.buildTotals`.
class Purchases extends Table {
  TextColumn get id => text()();
  TextColumn get branchId =>
      text().nullable().withDefault(const Constant('branch-main'))();
  TextColumn get docNumber => text()();
  TextColumn get supplierId => text()();
  TextColumn get purchaseOrderId => text().nullable()();

  /// Supplier's own invoice number (free text, optional).
  TextColumn get invoiceNo => text().nullable()();

  DateTimeColumn get invoiceDate =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get dueDate => dateTime().nullable()();

  IntColumn get subtotalCents => integer().withDefault(const Constant(0))();
  IntColumn get discountCents => integer().withDefault(const Constant(0))();
  IntColumn get taxCents => integer().withDefault(const Constant(0))();
  IntColumn get roundOffCents => integer().withDefault(const Constant(0))();
  IntColumn get totalCents => integer().withDefault(const Constant(0))();

  /// Amount already paid against this purchase (mirrors the sum of
  /// supplier payments recorded against it; see pending payments, P4-P8).
  IntColumn get paidCents => integer().withDefault(const Constant(0))();

  TextColumn get attachmentPath => text().nullable()();
  TextColumn get notes => text().nullable()();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}

/// One purchased line: a medicine batch received into inventory.
class PurchaseItems extends Table {
  TextColumn get id => text()();
  TextColumn get purchaseId => text()();
  TextColumn get medicineId => text()();

  /// Resolved inventory batch (created or merged at purchase time).
  TextColumn get batchId => text().nullable()();
  TextColumn get batchNumber => text()();

  DateTimeColumn get manufacturingDate => dateTime().nullable()();
  DateTimeColumn get expiryDate => dateTime().nullable()();

  IntColumn get quantity => integer()();
  IntColumn get freeQuantity => integer().withDefault(const Constant(0))();

  /// GST-exclusive unit rate in paise.
  IntColumn get rateCents => integer()();
  IntColumn get discountCents => integer().withDefault(const Constant(0))();
  IntColumn get gstRate => integer()();
  IntColumn get taxCents => integer().withDefault(const Constant(0))();

  /// Gross line total including tax, in paise.
  IntColumn get lineTotalCents => integer()();

  @override
  Set<Column> get primaryKey => {id};
}
