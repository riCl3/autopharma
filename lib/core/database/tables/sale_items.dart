import 'package:drift/drift.dart';

/// Line items belonging to a sale, with medicine/batch snapshots taken at
/// sale time so later master edits never rewrite history (plan SA1).
/// One row per (medicine, batch) allocation from FEFO deduction.
class SaleItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get saleId => text()();
  TextColumn get medicineId => text()();
  TextColumn get batchId => text().nullable()();

  // Snapshot fields (survive later medicine edits/deactivation).
  TextColumn get medicineName => text().nullable()();
  TextColumn get hsnCode => text().nullable()();
  IntColumn get gstRate => integer().nullable()();
  IntColumn get mrpCents => integer().nullable()();

  IntColumn get quantity => integer()();

  /// Unit selling price (GST-inclusive), in paise.
  IntColumn get unitPriceCents => integer()();

  /// Gross line amount before discounts (quantity × unit price).
  IntColumn get subtotalCents => integer()();

  IntColumn get discountCents => integer().withDefault(const Constant(0))();
  IntColumn get discountPercent => integer().withDefault(const Constant(0))();

  /// Taxable value and tax of the net (post-discount) line amount.
  IntColumn get taxableCents => integer().withDefault(const Constant(0))();
  IntColumn get taxCents => integer().withDefault(const Constant(0))();

  /// Net line total after discounts, including tax.
  IntColumn get lineTotalCents => integer().withDefault(const Constant(0))();

  /// Per-unit purchase cost snapshot for gross-profit reports (nullable
  /// for legacy rows sold before P5).
  IntColumn get costCents => integer().nullable()();
}
