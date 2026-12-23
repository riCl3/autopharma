import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/branches/domain/branch_notifier.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/data/demo_sales_seed.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/inventory/domain/low_stock_service.dart';

/// One batch row in the inventory table.
class InventoryBatchRow {
  InventoryBatchRow({required this.item, required this.batch});

  final InventoryItem item;
  final InventoryBatchData batch;

  Medicine get medicine => item.medicine;

  /// Batch status. Low stock follows the medicine's total usable stock, so a
  /// batch never looks healthy when the medicine as a whole is running low.
  String get status {
    if (isExpired) return 'Expired';
    if (usableQuantity(batch) <= 0) return 'Out of stock';
    if (item.isLowStock) return 'Low stock';
    return 'In stock';
  }

  bool get isExpired => isBatchExpired(batch.expiryDate);

  bool get isExpiringSoon => isNearExpiry(batch, withinDays: 30);
}

/// Aggregated state for the inventory module.
class InventoryState {
  InventoryState({
    required this.items,
    required this.adjustments,
    this.recentMovements = const [],
    this.outgoingUnits30d = 0,
    this.incomingUnits = 0,
  });

  final List<InventoryItem> items;
  final List<StockAdjustment> adjustments;

  /// Latest ledger entries across batches (plan B5).
  final List<StockMovement> recentMovements;

  /// Units sold (sale movements) in the last 30 days (plan B5 outgoing).
  final int outgoingUnits30d;

  /// Remaining units on open/partially-received purchase orders.
  final int incomingUnits;

  int get totalMedicines => items.length;

  int get totalUsableUnits =>
      items.fold<int>(0, (sum, item) => sum + item.usableUnits);

  int get lowStockCount => LowStockService.countForItems(items);

  int get outOfStockCount => items.where((i) => i.isOutOfStock).length;

  int get expiredBatchCount =>
      items.fold<int>(0, (sum, item) => sum + item.expiredBatchCount);

  int get nearExpiryBatchCount =>
      items.fold<int>(0, (sum, item) => sum + item.nearExpiryBatchCount);

  int get batchCount =>
      items.fold<int>(0, (sum, item) => sum + item.batches.length);

  /// All batches, flattened and sorted by medicine then expiry.
  List<InventoryBatchRow> get batchRows {
    final rows = <InventoryBatchRow>[
      for (final item in items)
        for (final batch in item.batches)
          InventoryBatchRow(item: item, batch: batch),
    ];
    rows.sort((a, b) {
      final byMedicine = a.medicine.name.compareTo(b.medicine.name);
      if (byMedicine != 0) return byMedicine;
      final aExpiry = a.batch.expiryDate ?? DateTime(9999);
      final bExpiry = b.batch.expiryDate ?? DateTime(9999);
      return aExpiry.compareTo(bExpiry);
    });
    return rows;
  }

  InventoryBatchRow? rowForBatch(String batchId) {
    for (final row in batchRows) {
      if (row.batch.id == batchId) return row;
    }
    return null;
  }
}

/// Business logic for the inventory module: loads batch-level stock and
/// applies validated stock adjustments.
class InventoryNotifier extends AsyncNotifier<InventoryState> {
  InventoryRepository get _repo => ref.read(inventoryRepositoryProvider);

  @override
  Future<InventoryState> build() async {
    await seedInventoryIfEmpty(ref.read(appDatabaseProvider));
    await seedDemoSalesIfEmpty(ref.read(appDatabaseProvider));
    final branchId = ref.watch(activeBranchIdProvider);
    final items = await _repo.getInventoryItems(branchId: branchId);
    final adjustments = await _repo.getAdjustments(branchId: branchId);
    final recentMovements = await _repo.getRecentMovements(limit: 200);
    final since30d = DateTime.now().subtract(const Duration(days: 30));
    final outgoing = await _repo.getOutgoingUnitsSince(since30d);
    final incoming = await _repo.getIncomingOrderedUnits();
    return InventoryState(
      items: items,
      adjustments: adjustments,
      recentMovements: recentMovements,
      outgoingUnits30d: outgoing,
      incomingUnits: incoming,
    );
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  Future<void> adjustStock({
    required String batchId,
    required StockAdjustmentReason reason,
    required int input,
  }) async {
    final actor = ref.read(authNotifierProvider).asData?.value.currentUser;
    await _repo.adjustStock(
      batchId: batchId,
      reason: reason,
      input: input,
      employeeId: actor?.id,
      employeeName: actor?.name,
      employeeRole: actor?.role,
    );
    ref.invalidateSelf();
  }

  /// Chronological ledger for one batch (plan B3 detail panel).
  Future<List<StockMovement>> getBatchMovements(String batchId) =>
      _repo.getBatchMovements(batchId);

  Future<InventoryBatchData> createBatch({
    required String medicineId,
    required String batchNumber,
    required int quantity,
    int? purchasePriceCents,
    int? sellingPriceCents,
    DateTime? manufacturingDate,
    DateTime? expiryDate,
  }) async {
    final batch = await _repo.createBatch(
      medicineId: medicineId,
      batchNumber: batchNumber,
      quantity: quantity,
      purchasePriceCents: purchasePriceCents,
      sellingPriceCents: sellingPriceCents,
      manufacturingDate: manufacturingDate,
      expiryDate: expiryDate,
      branchId: ref.read(activeBranchIdProvider),
    );
    ref.invalidateSelf();
    return batch;
  }

  Future<void> updateBatch(InventoryBatchData batch) async {
    await _repo.updateBatch(batch);
    ref.invalidateSelf();
  }

  // --- Physical stock count (plan B4) --------------------------------------

  Future<StockCount> getOrCreateDraftStockCount() =>
      _repo.createOrGetDraftStockCount();

  Future<List<StockCountLine>> getStockCountLines(String stockCountId) =>
      _repo.getStockCountLines(stockCountId);

  Future<void> setCountedQuantity(String lineId, int? counted) =>
      _repo.setCountedQuantity(lineId, counted);

  Future<int> applyStockCount(String stockCountId) async {
    final actor = ref.read(authNotifierProvider).asData?.value.currentUser;
    final corrected = await _repo.applyStockCount(
      stockCountId,
      employeeId: actor?.id,
      employeeName: actor?.name,
      employeeRole: actor?.role,
    );
    ref.invalidateSelf();
    return corrected;
  }
}

final inventoryRepositoryProvider = Provider<InventoryRepository>((ref) {
  return InventoryRepositoryImpl(ref.watch(appDatabaseProvider));
});

final inventoryNotifierProvider =
    AsyncNotifierProvider<InventoryNotifier, InventoryState>(
      InventoryNotifier.new,
    );
