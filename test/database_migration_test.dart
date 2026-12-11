import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/inventory/data/demo_sales_seed.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';

void main() {
  test(
    'v1 database missing batch tables upgrades and seeds without error',
    () async {
      final dir = await Directory.systemTemp.createTemp('autopharma_mig_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/old.db');

      // Simulate a v1 database: batch tables absent, user_version = 1.
      var db = AppDatabase.custom(NativeDatabase(file));
      await db.customStatement(
        'DROP TABLE IF EXISTS inventory_batch',
      );
      await db.customStatement(
        'DROP TABLE IF EXISTS stock_adjustments',
      );
      await db.customStatement('PRAGMA user_version = 1');
      await db.close();

      // Reopening must run the v2 migration and recreate the tables.
      db = AppDatabase.custom(NativeDatabase(file));
      addTearDown(db.close);

      final tables =
          await db
                  .customSelect(
                    "SELECT name FROM sqlite_master WHERE type = 'table'",
                  )
                  .get()
                  .then((rows) => rows.map((r) => r.read<String>('name')).toSet());
      expect(tables, contains('inventory_batch'));
      expect(tables, contains('stock_adjustments'));

      // The whole seed chain used by the dashboard must now succeed.
      await seedInventoryIfEmpty(db);
      await seedDemoSalesIfEmpty(db);
      final sales = await db.select(db.sales).get();
      expect(sales.length, greaterThan(300));
    },
  );
}
