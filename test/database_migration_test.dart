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
      await db.customStatement('DROP TABLE IF EXISTS inventory_batch');
      await db.customStatement('DROP TABLE IF EXISTS stock_adjustments');
      await db.customStatement('PRAGMA user_version = 1');
      await db.close();

      // Reopening must run the v2 migration and recreate the tables.
      db = AppDatabase.custom(NativeDatabase(file));
      addTearDown(db.close);

      final tables = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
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

  test('v2 database gains medicine master columns without data loss', () async {
    final dir = await Directory.systemTemp.createTemp('autopharma_mig_v2_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v2.db');
    final now = DateTime(2026, 1, 5);

    var db = AppDatabase.custom(NativeDatabase(file));
    await db
        .into(db.medicines)
        .insert(
          Medicine(
            id: 'legacy-1',
            name: 'Legacy Paracetamol',
            sellPriceCents: 777,
            stock: 9,
            minStockLevel: 4,
            gstRate: 12,
            prescriptionRequired: false,
            isActive: true,
            createdAt: now,
            updatedAt: now,
          ),
        );

    // Simulate the v2 schema by removing the columns added in v3.
    await db.customStatement('DROP INDEX IF EXISTS idx_medicines_barcode');
    // Drift maps Dart names to snake_case SQL columns.
    const v3Columns = [
      'brand_name',
      'generic_name',
      'manufacturer',
      'strength',
      'dosage_form',
      'pack_size',
      'sale_unit',
      'hsn_code',
      'gst_rate',
      'barcode',
      'prescription_required',
      'purchase_price_cents',
      'mrp_cents',
      'rack_location',
      'category',
      'is_active',
    ];
    for (final column in v3Columns) {
      await db.customStatement('ALTER TABLE medicines DROP COLUMN $column');
    }
    await db.customStatement('PRAGMA user_version = 2');
    await db.close();

    // Reopening must add the columns and keep the legacy price/threshold.
    db = AppDatabase.custom(NativeDatabase(file));
    addTearDown(db.close);

    final medicine = await db.select(db.medicines).getSingle();
    expect(medicine.name, 'Legacy Paracetamol');
    expect(medicine.sellPriceCents, 777);
    expect(medicine.minStockLevel, 4);
    expect(medicine.stock, 9);
    expect(medicine.brandName, isNull);
    expect(medicine.gstRate, 12);
    expect(medicine.prescriptionRequired, isFalse);
    expect(medicine.isActive, isTrue);
  });

  test('v3 database gains document_sequences without data loss', () async {
    final dir = await Directory.systemTemp.createTemp('autopharma_mig_v3_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v3.db');
    final now = DateTime(2026, 1, 5);

    var db = AppDatabase.custom(NativeDatabase(file));
    await db
        .into(db.medicines)
        .insert(
          Medicine(
            id: 'current-1',
            name: 'Current Paracetamol',
            sellPriceCents: 500,
            stock: 3,
            minStockLevel: 2,
            gstRate: 12,
            prescriptionRequired: false,
            isActive: true,
            createdAt: now,
            updatedAt: now,
          ),
        );
    // Simulate the v3 schema (no document_sequences table yet).
    await db.customStatement('DROP TABLE IF EXISTS document_sequences');
    await db.customStatement('PRAGMA user_version = 3');
    await db.close();

    db = AppDatabase.custom(NativeDatabase(file));
    addTearDown(db.close);

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get()
        .then((rows) => rows.map((r) => r.read<String>('name')).toSet());
    expect(tables, contains('document_sequences'));

    final medicine = await db.select(db.medicines).getSingle();
    expect(medicine.name, 'Current Paracetamol');
    expect(medicine.sellPriceCents, 500);

    // The new table is usable immediately after upgrade.
    final sequences = await db.select(db.documentSequences).get();
    expect(sequences, isEmpty);
  });

  test(
    'pre-v3 database with snake_case price columns upgrades without null crash',
    () async {
      final dir = await Directory.systemTemp.createTemp('autopharma_mig_v5_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/v2real.db');
      final now = DateTime(2026, 1, 5);

      var db = AppDatabase.custom(NativeDatabase(file));
      await db
          .into(db.medicines)
          .insert(
            Medicine(
              id: 'legacy-2',
              name: 'Legacy Snake Case',
              sellPriceCents: 777,
              stock: 9,
              minStockLevel: 4,
              gstRate: 12,
              prescriptionRequired: false,
              isActive: true,
              createdAt: now,
              updatedAt: now,
            ),
          );
      // Simulate a real pre-v3 database: drift's default snake_case names.
      await db.customStatement(
        'ALTER TABLE medicines RENAME COLUMN priceCents TO price_cents',
      );
      await db.customStatement(
        'ALTER TABLE medicines RENAME COLUMN lowStockThreshold '
        'TO low_stock_threshold',
      );
      await db.customStatement('PRAGMA user_version = 4');
      await db.close();

      // Reopening must rename the columns (v5) instead of crashing reads
      // with "Null check operator used on a null value".
      db = AppDatabase.custom(NativeDatabase(file));
      addTearDown(db.close);

      final medicine = await db.select(db.medicines).getSingle();
      expect(medicine.sellPriceCents, 777);
      expect(medicine.minStockLevel, 4);

      final rows = await db.customSelect('PRAGMA table_info(medicines)').get();
      final columns = rows.map((r) => r.read<String>('name')).toSet();
      expect(columns, containsAll(<String>['priceCents', 'lowStockThreshold']));
      expect(columns, isNot(contains('price_cents')));
      expect(columns, isNot(contains('low_stock_threshold')));
    },
  );

  test('v5 database gains P2 tables and manufacturing date', () async {
    final dir = await Directory.systemTemp.createTemp('autopharma_mig_v6_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v5.db');
    final now = DateTime(2026, 1, 5);

    var db = AppDatabase.custom(NativeDatabase(file));
    await db
        .into(db.medicines)
        .insert(
          Medicine(
            id: 'p2-med',
            name: 'P2 Med',
            sellPriceCents: 250,
            stock: 7,
            minStockLevel: 3,
            gstRate: 12,
            prescriptionRequired: false,
            isActive: true,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db
        .into(db.inventoryBatch)
        .insert(
          InventoryBatchData(
            id: 'p2-batch',
            medicineId: 'p2-med',
            batchNumber: 'P2-001',
            quantity: 7,
            expiryDate: DateTime(2027, 1, 1),
            createdAt: now,
            updatedAt: now,
          ),
        );
    // Simulate the v5 schema (no P2 tables / manufacturing column).
    await db.customStatement('DROP TABLE IF EXISTS stock_movements');
    await db.customStatement('DROP TABLE IF EXISTS stock_count_lines');
    await db.customStatement('DROP TABLE IF EXISTS stock_counts');
    await db.customStatement(
      'ALTER TABLE inventory_batch DROP COLUMN manufacturing_date',
    );
    await db.customStatement('PRAGMA user_version = 5');
    await db.close();

    db = AppDatabase.custom(NativeDatabase(file));
    addTearDown(db.close);

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get()
        .then((rows) => rows.map((r) => r.read<String>('name')).toSet());
    expect(
      tables,
      containsAll(<String>[
        'stock_movements',
        'stock_counts',
        'stock_count_lines',
      ]),
    );

    final batch = await db.select(db.inventoryBatch).getSingle();
    expect(batch.batchNumber, 'P2-001');
    expect(batch.manufacturingDate, isNull);
    expect(batch.quantity, 7);
  });

  test('v6 database gains supplier tables without data loss', () async {
    final dir = await Directory.systemTemp.createTemp('autopharma_mig_v7_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v6.db');
    final now = DateTime(2026, 1, 5);

    var db = AppDatabase.custom(NativeDatabase(file));
    await db
        .into(db.medicines)
        .insert(
          Medicine(
            id: 'p3-med',
            name: 'P3 Med',
            sellPriceCents: 100,
            stock: 1,
            minStockLevel: 1,
            gstRate: 12,
            prescriptionRequired: false,
            isActive: true,
            createdAt: now,
            updatedAt: now,
          ),
        );
    // Simulate the v6 schema (no supplier tables yet).
    await db.customStatement('DROP TABLE IF EXISTS supplier_payments');
    await db.customStatement('DROP TABLE IF EXISTS suppliers');
    await db.customStatement('PRAGMA user_version = 6');
    await db.close();

    db = AppDatabase.custom(NativeDatabase(file));
    addTearDown(db.close);

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get()
        .then((rows) => rows.map((r) => r.read<String>('name')).toSet());
    expect(tables, containsAll(<String>['suppliers', 'supplier_payments']));

    final medicine = await db.select(db.medicines).getSingle();
    expect(medicine.name, 'P3 Med');
    expect(medicine.sellPriceCents, 100);
  });

  test('v7 database gains purchase tables and sale discount columns', () async {
    final dir = await Directory.systemTemp.createTemp('autopharma_mig_v8_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v7.db');
    final now = DateTime(2026, 1, 5);

    var db = AppDatabase.custom(NativeDatabase(file));
    await db
        .into(db.sales)
        .insert(
          Sale(
            id: 'legacy-sale',
            totalCents: 999,
            subtotalCents: 999,
            discountCents: 0,
            taxableCents: 0,
            taxCents: 0,
            roundOffCents: 0,
            paidCents: 0,
            dueCents: 0,
            status: 'completed',
            saleDate: now,
            createdAt: now,
          ),
        );
    // Simulate the v7 schema (no purchase tables / discount columns).
    for (final table in [
      'purchase_return_items',
      'purchase_returns',
      'purchase_order_items',
      'purchase_orders',
      'purchase_items',
      'purchases',
    ]) {
      await db.customStatement('DROP TABLE IF EXISTS $table');
    }
    await db.customStatement('ALTER TABLE sales DROP COLUMN subtotal_cents');
    await db.customStatement('ALTER TABLE sales DROP COLUMN discount_cents');
    await db.customStatement('PRAGMA user_version = 7');
    await db.close();

    db = AppDatabase.custom(NativeDatabase(file));
    addTearDown(db.close);

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get()
        .then((rows) => rows.map((r) => r.read<String>('name')).toSet());
    expect(
      tables,
      containsAll(<String>[
        'purchases',
        'purchase_items',
        'purchase_orders',
        'purchase_order_items',
        'purchase_returns',
        'purchase_return_items',
      ]),
    );

    // Legacy sale backfilled: subtotal = total, discount 0.
    final sale = await db.select(db.sales).getSingle();
    expect(sale.totalCents, 999);
    expect(sale.subtotalCents, 999);
    expect(sale.discountCents, 0);
  });

  test('v8 database gains P5 sales expansion without data loss', () async {
    final dir = await Directory.systemTemp.createTemp('autopharma_mig_v9_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v8.db');
    final now = DateTime(2026, 1, 5);

    var db = AppDatabase.custom(NativeDatabase(file));
    await db
        .into(db.medicines)
        .insert(
          Medicine(
            id: 'p5-med',
            name: 'P5 Med',
            hsnCode: '30049099',
            gstRate: 12,
            mrpCents: 600,
            sellPriceCents: 500,
            stock: 4,
            minStockLevel: 1,
            prescriptionRequired: false,
            isActive: true,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db
        .into(db.sales)
        .insert(
          Sale(
            id: 'p5-sale',
            totalCents: 500,
            subtotalCents: 500,
            discountCents: 0,
            taxableCents: 0,
            taxCents: 0,
            roundOffCents: 0,
            paidCents: 0,
            dueCents: 0,
            status: 'completed',
            saleDate: now,
            createdAt: now,
          ),
        );
    await db
        .into(db.saleItems)
        .insert(
          SaleItem(
            id: 0,
            saleId: 'p5-sale',
            medicineId: 'p5-med',
            quantity: 1,
            unitPriceCents: 500,
            subtotalCents: 500,
            discountCents: 0,
            discountPercent: 0,
            taxableCents: 0,
            taxCents: 0,
            lineTotalCents: 500,
          ),
        );
    // Simulate the v8 schema.
    for (final table in [
      'held_bills',
      'sale_return_items',
      'sale_returns',
      'payments',
    ]) {
      await db.customStatement('DROP TABLE IF EXISTS $table');
    }
    for (final column in [
      'invoice_no',
      'taxable_cents',
      'tax_cents',
      'round_off_cents',
      'paid_cents',
      'due_cents',
      'status',
      'cashier',
      'notes',
    ]) {
      await db.customStatement('ALTER TABLE sales DROP COLUMN $column');
    }
    for (final column in [
      'batch_id',
      'medicine_name',
      'hsn_code',
      'gst_rate',
      'mrp_cents',
      'discount_cents',
      'discount_percent',
      'taxable_cents',
      'tax_cents',
      'line_total_cents',
      'cost_cents',
    ]) {
      await db.customStatement('ALTER TABLE sale_items DROP COLUMN $column');
    }
    await db.customStatement('PRAGMA user_version = 8');
    await db.close();

    db = AppDatabase.custom(NativeDatabase(file));
    addTearDown(db.close);

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get()
        .then((rows) => rows.map((r) => r.read<String>('name')).toSet());
    expect(
      tables,
      containsAll(<String>[
        'payments',
        'sale_returns',
        'sale_return_items',
        'held_bills',
      ]),
    );

    final sale = await db.select(db.sales).getSingle();
    expect(sale.invoiceNo, startsWith('INV/BACKFILL-'));
    expect(sale.paidCents, 500);
    expect(sale.dueCents, 0);
    expect(sale.status, 'completed');

    final item = await db.select(db.saleItems).getSingle();
    expect(item.medicineName, 'P5 Med');
    expect(item.hsnCode, '30049099');
    expect(item.gstRate, 12);
    expect(item.lineTotalCents, 500);
  });

  test('v9 database gains customer accounts without data loss', () async {
    final dir = await Directory.systemTemp.createTemp('autopharma_mig_v10_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v9.db');
    final now = DateTime(2026, 1, 5);

    var db = AppDatabase.custom(NativeDatabase(file));
    await db
        .into(db.customers)
        .insert(
          Customer(
            id: 'cust-v9',
            name: 'Legacy Customer',
            phone: '9999900000',
            openingBalanceCents: 0,
            createdAt: now,
          ),
        );
    await db.customStatement('DROP TABLE IF EXISTS customer_payments');
    await db.customStatement('ALTER TABLE customers DROP COLUMN gstin');
    await db.customStatement(
      'ALTER TABLE customers DROP COLUMN opening_balance_cents',
    );
    await db.customStatement('PRAGMA user_version = 9');
    await db.close();

    db = AppDatabase.custom(NativeDatabase(file));
    addTearDown(db.close);

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get()
        .then((rows) => rows.map((r) => r.read<String>('name')).toSet());
    expect(tables, contains('customer_payments'));

    final customer = await db.select(db.customers).getSingle();
    expect(customer.name, 'Legacy Customer');
    expect(customer.gstin, isNull);
    expect(customer.openingBalanceCents, 0);
  });

  test('v10 database gains store_settings without data loss', () async {
    final dir = await Directory.systemTemp.createTemp('autopharma_mig_v11_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v10.db');

    var db = AppDatabase.custom(NativeDatabase(file));
    await db
        .into(db.customers)
        .insert(
          Customer(
            id: 'cust-v10',
            name: 'Existing Customer',
            openingBalanceCents: 0,
            createdAt: DateTime(2026, 2, 1),
          ),
        );
    await db.customStatement('DROP TABLE IF EXISTS store_settings');
    await db.customStatement('PRAGMA user_version = 10');
    await db.close();

    db = AppDatabase.custom(NativeDatabase(file));
    addTearDown(db.close);

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get()
        .then((rows) => rows.map((r) => r.read<String>('name')).toSet());
    expect(tables, contains('store_settings'));

    final customer = await db.select(db.customers).getSingle();
    expect(customer.name, 'Existing Customer');
  });

  test('v11 database gains prescriptions and prescriptionPrefix without data loss', () async {
    final dir = await Directory.systemTemp.createTemp('autopharma_mig_v12_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v11.db');

    var db = AppDatabase.custom(NativeDatabase(file));
    await db.into(db.storeSettings).insert(
      StoreSettingsCompanion.insert(),
    );
    await db.customStatement('DROP TABLE IF EXISTS prescriptions');
    await db.customStatement('ALTER TABLE sales DROP COLUMN prescription_id');
    await db.customStatement(
      'ALTER TABLE store_settings DROP COLUMN prescription_prefix',
    );
    await db.customStatement('PRAGMA user_version = 11');
    await db.close();

    db = AppDatabase.custom(NativeDatabase(file));
    addTearDown(db.close);

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get()
        .then((rows) => rows.map((r) => r.read<String>('name')).toSet());
    expect(tables, contains('prescriptions'));

    final settings = await db.select(db.storeSettings).getSingle();
    expect(settings.prescriptionPrefix, 'RX');
  });
}
