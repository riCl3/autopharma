import 'package:drift/drift.dart';

/// Sales (invoice header) table — expanded in P5 (plan SA1).
/// Prices are GST-inclusive; [taxableCents] + [taxCents] + round-off and
/// discount reconcile subtotal → total.
class Sales extends Table {
  TextColumn get id => text()();
  TextColumn get branchId =>
      text().nullable().withDefault(const Constant('branch-main'))();
  TextColumn get invoiceNo => text().nullable()();
  TextColumn get customerId => text().nullable()();

  IntColumn get subtotalCents => integer().withDefault(const Constant(0))();
  IntColumn get discountCents => integer().withDefault(const Constant(0))();
  IntColumn get taxableCents => integer().withDefault(const Constant(0))();
  IntColumn get taxCents => integer().withDefault(const Constant(0))();
  IntColumn get roundOffCents => integer().withDefault(const Constant(0))();
  IntColumn get totalCents => integer()();
  IntColumn get paidCents => integer().withDefault(const Constant(0))();
  IntColumn get dueCents => integer().withDefault(const Constant(0))();

  /// completed | held | cancelled
  TextColumn get status => text().withDefault(const Constant('completed'))();

  /// Active employee name (legacy receipt column) and accountability IDs (§11).
  TextColumn get cashier => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get modifiedByEmployeeId => text().nullable()();
  TextColumn get modifiedByName => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get prescriptionId => text().nullable()();

  DateTimeColumn get saleDate =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
