import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

import 'tables/medicines.dart';
import 'tables/customers.dart';
import 'tables/sales.dart';
import 'tables/sale_items.dart';
import 'tables/inventory_batch.dart';
import 'tables/stock_adjustments.dart';

part 'app_database.g.dart';

/// Local SQLite database (offline-only). No network, no sync.
@DriftDatabase(
  tables: [
    Medicines,
    Customers,
    Sales,
    SaleItems,
    InventoryBatch,
    StockAdjustments,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// Creates a database from an existing [executor]. Used by tests.
  AppDatabase.custom(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from >= 2) return;
      // Databases created before the batch tables existed (schema v1 had
      // only medicines/customers/sales/sale_items) are missing them.
      // Create whichever tables are absent instead of failing on insert.
      final rows = await customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      ).get();
      final existing = rows.map((r) => r.read<String>('name')).toSet();
      for (final table in allTables) {
        if (!existing.contains(table.actualTableName)) {
          await m.createTable(table);
        }
      }
    },
  );
}

/// Opens (creating if needed) the database file in the app documents directory.
LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'autopharma.db'));
    return NativeDatabase(file);
  });
}
