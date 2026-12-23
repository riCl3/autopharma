import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

import 'tables/medicines.dart';
import 'tables/customers.dart';
import 'tables/customer_payments.dart';
import 'tables/sales.dart';
import 'tables/sale_items.dart';
import 'tables/inventory_batch.dart';
import 'tables/stock_adjustments.dart';
import 'tables/document_sequences.dart';
import 'tables/stock_movements.dart';
import 'tables/stock_counts.dart';
import 'tables/suppliers.dart';
import 'tables/supplier_payments.dart';
import 'tables/purchases.dart';
import 'tables/purchase_orders.dart';
import 'tables/purchase_returns.dart';
import 'tables/payments.dart';
import 'tables/sale_returns.dart';
import 'tables/held_bills.dart';
import 'tables/store_settings.dart';
import 'tables/prescriptions.dart';
import 'tables/employees.dart';
import 'tables/activity_logs.dart';
import 'tables/notification_receipts.dart';
import 'tables/branches.dart';
import 'tables/stock_transfers.dart';

part 'app_database.g.dart';

/// Local SQLite database (offline-only). No network, no sync.
@DriftDatabase(
  tables: [
    Medicines,
    Customers,
    CustomerPayments,
    Sales,
    SaleItems,
    InventoryBatch,
    StockAdjustments,
    DocumentSequences,
    StockMovements,
    StockCounts,
    StockCountLines,
    Suppliers,
    SupplierPayments,
    Purchases,
    PurchaseItems,
    PurchaseOrders,
    PurchaseOrderItems,
    PurchaseReturns,
    PurchaseReturnItems,
    Payments,
    SaleReturns,
    SaleReturnItems,
    HeldBills,
    StoreSettings,
    Prescriptions,
    Employees,
    ActivityLogs,
    NotificationReceipts,
    Branches,
    StockTransfers,
    StockTransferItems,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// Creates a database from an existing [executor]. Used by tests.
  AppDatabase.custom(super.executor);

  @override
  int get schemaVersion => 15;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _ensureMedicineIndexes();
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_batch_expiry '
        'ON inventory_batch (expiry_date)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_movements_batch '
        'ON stock_movements (batch_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_suppliers_name '
        'ON suppliers (name)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_suppliers_phone '
        'ON suppliers (phone)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_customer_payments_customer '
        'ON customer_payments (customer_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_prescriptions_customer '
        'ON prescriptions (customer_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_prescriptions_sale '
        'ON prescriptions (sale_id)',
      );
      await customStatement(
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_employees_username '
        'ON employees (username)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_activity_logs_created '
        'ON activity_logs (created_at)',
      );
      await customStatement(
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_branches_code '
        'ON branches (code)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_batch_branch '
        'ON inventory_batch (branch_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_sales_branch '
        'ON sales (branch_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_purchases_branch '
        'ON purchases (branch_id)',
      );
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // Databases created before the batch tables existed (schema v1 had
        // only medicines/customers/sales/sale_items) are missing them.
        // Create whichever tables are absent instead of failing on insert.
        for (final table in allTables) {
          await _createTableIfMissing(m, table);
        }
      }
      if (from < 3) {
        await _addMissingMedicineColumns(m);
        await _ensureMedicineIndexes();
      }
      if (from < 4) {
        await _createTableIfMissing(m, documentSequences);
      }
      if (from < 5) {
        await _renameLegacyMedicineColumns();
      }
      if (from < 6) {
        // Batch manufacturing date, movement ledger, stock counts (P2).
        await _addColumnIfMissing(
          m,
          inventoryBatch,
          inventoryBatch.manufacturingDate,
        );
        await _createTableIfMissing(m, stockMovements);
        await _createTableIfMissing(m, stockCounts);
        await _createTableIfMissing(m, stockCountLines);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_batch_expiry '
          'ON inventory_batch (expiry_date)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_movements_batch '
          'ON stock_movements (batch_id)',
        );
      }
      if (from < 7) {
        // Suppliers + payments (P3).
        await _createTableIfMissing(m, suppliers);
        await _createTableIfMissing(m, supplierPayments);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_suppliers_name '
          'ON suppliers (name)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_suppliers_phone '
          'ON suppliers (phone)',
        );
      }
      if (from < 8) {
        // Purchases, purchase orders, purchase returns (P4) and the
        // billing-discount columns on sales.
        await _createTableIfMissing(m, purchases);
        await _createTableIfMissing(m, purchaseItems);
        await _createTableIfMissing(m, purchaseOrders);
        await _createTableIfMissing(m, purchaseOrderItems);
        await _createTableIfMissing(m, purchaseReturns);
        await _createTableIfMissing(m, purchaseReturnItems);
        await _addColumnIfMissing(m, sales, sales.subtotalCents);
        await _addColumnIfMissing(m, sales, sales.discountCents);
        // Backfill: pre-discount sales had subtotal == total.
        await customStatement(
          'UPDATE sales SET subtotal_cents = total_cents '
          'WHERE subtotal_cents = 0',
        );
      }
      if (from < 9) {
        // Sales expansion + payments/returns/held bills (P5).
        await _createTableIfMissing(m, payments);
        await _createTableIfMissing(m, saleReturns);
        await _createTableIfMissing(m, saleReturnItems);
        await _createTableIfMissing(m, heldBills);
        for (final column in <GeneratedColumn<Object>>[
          sales.invoiceNo,
          sales.taxableCents,
          sales.taxCents,
          sales.roundOffCents,
          sales.paidCents,
          sales.dueCents,
          sales.status,
          sales.cashier,
          sales.notes,
        ]) {
          await _addColumnIfMissing(m, sales, column);
        }
        for (final column in <GeneratedColumn<Object>>[
          saleItems.batchId,
          saleItems.medicineName,
          saleItems.hsnCode,
          saleItems.gstRate,
          saleItems.mrpCents,
          saleItems.discountCents,
          saleItems.discountPercent,
          saleItems.taxableCents,
          saleItems.taxCents,
          saleItems.lineTotalCents,
          saleItems.costCents,
        ]) {
          await _addColumnIfMissing(m, saleItems, column);
        }
        // Legacy backfills.
        await customStatement(
          "UPDATE sales SET paid_cents = total_cents, taxable_cents = total_cents "
          "WHERE paid_cents = 0",
        );
        await customStatement(
          "UPDATE sales SET invoice_no = 'INV/BACKFILL-' || rowid "
          "WHERE invoice_no IS NULL",
        );
        await customStatement(
          'UPDATE sale_items SET '
          'medicine_name = (SELECT name FROM medicines WHERE medicines.id = sale_items.medicine_id), '
          'hsn_code = (SELECT hsn_code FROM medicines WHERE medicines.id = sale_items.medicine_id), '
          'gst_rate = (SELECT gst_rate FROM medicines WHERE medicines.id = sale_items.medicine_id), '
          'mrp_cents = (SELECT mrp_cents FROM medicines WHERE medicines.id = sale_items.medicine_id), '
          'line_total_cents = subtotal_cents, taxable_cents = subtotal_cents '
          'WHERE medicine_name IS NULL',
        );
      }
      if (from < 10) {
        // Customer accounts: GSTIN, opening balance, customer_payments.
        await _addColumnIfMissing(m, customers, customers.gstin);
        await _addColumnIfMissing(
          m,
          customers,
          customers.openingBalanceCents,
        );
        await _createTableIfMissing(m, customerPayments);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_customer_payments_customer '
          'ON customer_payments (customer_id)',
        );
      }
      if (from < 11) {
        await _createTableIfMissing(m, storeSettings);
      }
      if (from < 12) {
        await _createTableIfMissing(m, prescriptions);
        await _addColumnIfMissing(m, sales, sales.prescriptionId);
        await _addColumnIfMissing(
          m,
          storeSettings,
          storeSettings.prescriptionPrefix,
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_prescriptions_customer '
          'ON prescriptions (customer_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_prescriptions_sale '
          'ON prescriptions (sale_id)',
        );
      }
      if (from < 13) {
        await _createTableIfMissing(m, employees);
        await _createTableIfMissing(m, activityLogs);
        await _addColumnIfMissing(m, sales, sales.employeeId);
        await _addColumnIfMissing(m, sales, sales.modifiedByEmployeeId);
        await _addColumnIfMissing(m, sales, sales.modifiedByName);
        await _addColumnIfMissing(m, storeSettings, storeSettings.requireLogin);
        await customStatement(
          'CREATE UNIQUE INDEX IF NOT EXISTS idx_employees_username '
          'ON employees (username)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_activity_logs_created '
          'ON activity_logs (created_at)',
        );
      }
      if (from < 14) {
        await _createTableIfMissing(m, notificationReceipts);
        await _addColumnIfMissing(
          m,
          storeSettings,
          storeSettings.expiryAlertDays,
        );
        await _addColumnIfMissing(
          m,
          storeSettings,
          storeSettings.subscriptionPlanName,
        );
        await _addColumnIfMissing(
          m,
          storeSettings,
          storeSettings.subscriptionExpiresAt,
        );
        await _addColumnIfMissing(
          m,
          storeSettings,
          storeSettings.subscriptionReminderDays,
        );
      }
      if (from < 15) {
        await _createTableIfMissing(m, branches);
        await _createTableIfMissing(m, stockTransfers);
        await _createTableIfMissing(m, stockTransferItems);
        await _addColumnIfMissing(m, inventoryBatch, inventoryBatch.branchId);
        await _addColumnIfMissing(m, sales, sales.branchId);
        await _addColumnIfMissing(m, purchases, purchases.branchId);
        await _addColumnIfMissing(m, stockAdjustments, stockAdjustments.branchId);
        await _addColumnIfMissing(m, stockMovements, stockMovements.branchId);
        await _addColumnIfMissing(m, employees, employees.assignedBranchId);
        await _addColumnIfMissing(m, employees, employees.allBranchesAccess);
        await customStatement(
          'CREATE UNIQUE INDEX IF NOT EXISTS idx_branches_code '
          'ON branches (code)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_batch_branch '
          'ON inventory_batch (branch_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_sales_branch '
          'ON sales (branch_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_purchases_branch '
          'ON purchases (branch_id)',
        );
      }
    },
  );

  /// Renames the legacy snake_case medicine columns to the names the
  /// current table definition expects (schema v5).
  ///
  /// Databases created at schema ≤ v2 stored `sellPriceCents` as
  /// `price_cents` and `minStockLevel` as `low_stock_threshold` (drift's
  /// default snake_case naming), while the v3 rename mapped them to
  /// camelCase `priceCents`/`lowStockThreshold` via `.named()`. Reading a
  /// pre-v3 database therefore returned null for both columns and crashed
  /// with "Null check operator used on a null value". Renaming the columns
  /// in place preserves all data; fresh installs already use the new names.
  Future<void> _renameLegacyMedicineColumns() async {
    final rows = await customSelect('PRAGMA table_info(medicines)').get();
    final existing = rows.map((r) => r.read<String>('name')).toSet();
    const renames = {
      'price_cents': 'priceCents',
      'low_stock_threshold': 'lowStockThreshold',
    };
    for (final entry in renames.entries) {
      if (existing.contains(entry.key) && !existing.contains(entry.value)) {
        await customStatement(
          'ALTER TABLE medicines RENAME COLUMN ${entry.key} TO ${entry.value}',
        );
      }
    }
  }

  /// Creates [table] only when it does not already exist (plan F1).
  Future<void> _createTableIfMissing(Migrator m, TableInfo table) async {
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable.withString(table.actualTableName)],
    ).get();
    if (rows.isEmpty) {
      await m.createTable(table);
    }
  }

  /// Adds [column] to [table] only when the column is missing (plan F1).
  Future<void> _addColumnIfMissing(
    Migrator m,
    TableInfo table,
    GeneratedColumn column,
  ) async {
    final rows = await customSelect(
      'PRAGMA table_info(${table.actualTableName})',
    ).get();
    final existing = rows.map((r) => r.read<String>('name')).toSet();
    if (!existing.contains(column.name)) {
      await m.addColumn(table, column);
    }
  }

  /// Adds only the medicine columns a database is missing. Existing columns
  /// (including the renamed `priceCents`/`lowStockThreshold`) are untouched so
  /// no medicine data is lost during the upgrade.
  Future<void> _addMissingMedicineColumns(Migrator m) async {
    final columns = <GeneratedColumn<Object>>[
      medicines.brandName,
      medicines.genericName,
      medicines.manufacturer,
      medicines.strength,
      medicines.dosageForm,
      medicines.packSize,
      medicines.saleUnit,
      medicines.hsnCode,
      medicines.gstRate,
      medicines.barcode,
      medicines.prescriptionRequired,
      medicines.purchasePriceCents,
      medicines.mrpCents,
      medicines.rackLocation,
      medicines.category,
      medicines.isActive,
    ];
    for (final column in columns) {
      await _addColumnIfMissing(m, medicines, column);
    }
  }

  Future<void> _ensureMedicineIndexes() async {
    // Partial unique index: barcodes are unique when present, while medicines
    // without a barcode are allowed to coexist.
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_medicines_barcode '
      'ON medicines (barcode) WHERE barcode IS NOT NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_medicines_name ON medicines (name)',
    );
  }
}

/// Opens (creating if needed) the database file in the app documents directory.
LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'autopharma.db'));
    return NativeDatabase(file);
  });
}
