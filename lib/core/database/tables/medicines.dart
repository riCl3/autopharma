import 'package:drift/drift.dart';

/// Medicines (product master) table.
///
/// A medicine is the product definition; physical stock lives in batches
/// (`inventory_batch`). [stock] is a denormalised total of usable units kept in
/// sync by the inventory repository so sales/evidence queries stay cheap.
class Medicines extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get sku => text().nullable()();

  // Identity.
  TextColumn get brandName => text().nullable()();
  TextColumn get genericName => text().nullable()();
  TextColumn get manufacturer => text().nullable()();
  TextColumn get strength => text().nullable()();
  TextColumn get dosageForm => text().nullable()();

  // Packing, tax & identification.
  TextColumn get packSize => text().nullable()();
  TextColumn get saleUnit => text().nullable()();
  TextColumn get hsnCode => text().nullable()();
  IntColumn get gstRate => integer().withDefault(const Constant(12))();
  TextColumn get barcode => text().nullable()();
  BoolColumn get prescriptionRequired =>
      boolean().withDefault(const Constant(false))();

  // Pricing & storage.
  // `sellPriceCents` maps to the legacy `priceCents` column so existing
  // databases keep their data without a table rebuild.
  IntColumn get sellPriceCents => integer().named('priceCents')();
  IntColumn get purchasePriceCents => integer().nullable()();
  IntColumn get mrpCents => integer().nullable()();
  IntColumn get minStockLevel =>
      integer().named('lowStockThreshold').withDefault(const Constant(10))();
  TextColumn get rackLocation => text().nullable()();
  TextColumn get category => text().nullable()();

  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  IntColumn get stock => integer()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
