import 'package:drift/drift.dart';

/// Line items belonging to a sale.
class SaleItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get saleId => text()();
  TextColumn get medicineId => text()();
  IntColumn get quantity => integer()();
  IntColumn get unitPriceCents => integer()();
  IntColumn get subtotalCents => integer()();
}
