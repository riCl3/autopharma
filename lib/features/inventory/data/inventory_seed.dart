import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

/// Seeds the local database with a realistic pharmacy inventory the first
/// time the app runs, so the inventory module has data to work with.
///
/// Everything is written to SQLite; the UI still reads exclusively from the
/// database. Seeding is skipped when any medicine already exists.
Future<void> seedInventoryIfEmpty(AppDatabase db) async {
  final existing = await db.select(db.medicines).get();
  if (existing.isNotEmpty) return;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  DateTime inDays(int days) => today.add(Duration(days: days));

  final batches = <InventoryBatchData>[
    // Paracetamol — healthy stock plus a near-expiry batch.
    InventoryBatchData(
      id: 'bat-par-001',
      medicineId: 'med-paracetamol',
      batchNumber: 'PAR-001',
      quantity: 120,
      purchasePriceCents: 300,
      sellingPriceCents: 500,
      expiryDate: inDays(210),
      createdAt: now,
      updatedAt: now,
    ),
    InventoryBatchData(
      id: 'bat-par-002',
      medicineId: 'med-paracetamol',
      batchNumber: 'PAR-002',
      quantity: 18,
      purchasePriceCents: 300,
      sellingPriceCents: 500,
      expiryDate: inDays(25),
      createdAt: now,
      updatedAt: now,
    ),
    // Amoxicillin — one expired batch (not sellable) and one healthy batch.
    InventoryBatchData(
      id: 'bat-amx-001',
      medicineId: 'med-amoxicillin',
      batchNumber: 'AMX-001',
      quantity: 60,
      purchasePriceCents: 600,
      sellingPriceCents: 850,
      expiryDate: inDays(-12),
      createdAt: now,
      updatedAt: now,
    ),
    InventoryBatchData(
      id: 'bat-amx-002',
      medicineId: 'med-amoxicillin',
      batchNumber: 'AMX-002',
      quantity: 40,
      purchasePriceCents: 600,
      sellingPriceCents: 850,
      expiryDate: inDays(80),
      createdAt: now,
      updatedAt: now,
    ),
    // Ibuprofen — low stock.
    InventoryBatchData(
      id: 'bat-ibu-001',
      medicineId: 'med-ibuprofen',
      batchNumber: 'IBU-001',
      quantity: 8,
      purchasePriceCents: 420,
      sellingPriceCents: 650,
      expiryDate: inDays(55),
      createdAt: now,
      updatedAt: now,
    ),
    // Metformin — plenty in stock, plus an empty batch.
    InventoryBatchData(
      id: 'bat-met-001',
      medicineId: 'med-metformin',
      batchNumber: 'MET-001',
      quantity: 200,
      purchasePriceCents: 180,
      sellingPriceCents: 300,
      expiryDate: inDays(400),
      createdAt: now,
      updatedAt: now,
    ),
    InventoryBatchData(
      id: 'bat-met-002',
      medicineId: 'med-metformin',
      batchNumber: 'MET-002',
      quantity: 0,
      purchasePriceCents: 180,
      sellingPriceCents: 300,
      expiryDate: inDays(240),
      createdAt: now,
      updatedAt: now,
    ),
    // Omeprazole — fine.
    InventoryBatchData(
      id: 'bat-omp-001',
      medicineId: 'med-omeprazole',
      batchNumber: 'OMP-001',
      quantity: 45,
      purchasePriceCents: 500,
      sellingPriceCents: 720,
      expiryDate: inDays(65),
      createdAt: now,
      updatedAt: now,
    ),
    // Vitamin C — one batch expiring within 30 days.
    InventoryBatchData(
      id: 'bat-vit-001',
      medicineId: 'med-vitamin-c',
      batchNumber: 'VIT-001',
      quantity: 75,
      purchasePriceCents: 250,
      sellingPriceCents: 450,
      expiryDate: inDays(150),
      createdAt: now,
      updatedAt: now,
    ),
    InventoryBatchData(
      id: 'bat-vit-002',
      medicineId: 'med-vitamin-c',
      batchNumber: 'VIT-002',
      quantity: 12,
      purchasePriceCents: 250,
      sellingPriceCents: 450,
      expiryDate: inDays(30),
      createdAt: now,
      updatedAt: now,
    ),
    // Zyrtec — low stock and near expiry.
    InventoryBatchData(
      id: 'bat-ztc-001',
      medicineId: 'med-zyrtec',
      batchNumber: 'ZTC-001',
      quantity: 3,
      purchasePriceCents: 380,
      sellingPriceCents: 610,
      expiryDate: inDays(8),
      createdAt: now,
      updatedAt: now,
    ),
    // Insulin — out of stock.
    InventoryBatchData(
      id: 'bat-ins-001',
      medicineId: 'med-insulin',
      batchNumber: 'INS-001',
      quantity: 0,
      purchasePriceCents: 1100,
      sellingPriceCents: 1500,
      expiryDate: inDays(90),
      createdAt: now,
      updatedAt: now,
    ),
  ];

  Medicine medicine(
    String id,
    String name,
    String sku,
    int priceCents,
    int threshold,
  ) {
    final usable = batches
        .where((b) => b.medicineId == id)
        .fold<int>(
          0,
          (sum, b) => sum + (isBatchExpired(b.expiryDate) ? 0 : b.quantity),
        );
    return Medicine(
      id: id,
      name: name,
      sku: sku,
      priceCents: priceCents,
      stock: usable,
      lowStockThreshold: threshold,
      createdAt: now,
      updatedAt: now,
    );
  }

  final medicines = <Medicine>[
    medicine('med-paracetamol', 'Paracetamol', 'PAR', 500, 20),
    medicine('med-amoxicillin', 'Amoxicillin', 'AMX', 850, 15),
    medicine('med-ibuprofen', 'Ibuprofen', 'IBU', 650, 10),
    medicine('med-metformin', 'Metformin', 'MET', 300, 25),
    medicine('med-omeprazole', 'Omeprazole', 'OMP', 720, 10),
    medicine('med-vitamin-c', 'Vitamin C', 'VIT', 450, 30),
    medicine('med-zyrtec', 'Zyrtec', 'ZTC', 610, 5),
    medicine('med-insulin', 'Insulin', 'INS', 1500, 5),
  ];

  final adjustments = <StockAdjustment>[
    StockAdjustment(
      id: 'adj-demo-001',
      batchId: 'bat-par-001',
      quantity: -5,
      reason: StockAdjustmentReason.damaged.dbValue,
      note: 'Torn blister packs',
      createdAt: now.subtract(const Duration(hours: 3)),
    ),
    StockAdjustment(
      id: 'adj-demo-002',
      batchId: 'bat-ztc-001',
      quantity: 2,
      reason: StockAdjustmentReason.correction.dbValue,
      note: 'Physical count',
      createdAt: now.subtract(const Duration(days: 1, hours: 2)),
    ),
    StockAdjustment(
      id: 'adj-demo-003',
      batchId: 'bat-amx-001',
      quantity: -10,
      reason: StockAdjustmentReason.expired.dbValue,
      note: 'Expired stock written off',
      createdAt: now.subtract(const Duration(days: 2)),
    ),
  ];

  await db.transaction(() async {
    await db.batch((b) {
      b.insertAll(db.medicines, medicines);
      b.insertAll(db.inventoryBatch, batches);
      b.insertAll(db.stockAdjustments, adjustments);
    });
  });
}
