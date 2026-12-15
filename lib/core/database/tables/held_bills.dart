import 'package:drift/drift.dart';

/// Held (suspended) POS bills (plan SA9). The cart is serialised as JSON
/// in [cartJson]: [{medicineId, quantity, batchId, discountPercent,
/// unitPriceCents}].
class HeldBills extends Table {
  TextColumn get id => text()();
  TextColumn get label => text().nullable()();
  TextColumn get cartJson => text()();
  IntColumn get discountPercent => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
