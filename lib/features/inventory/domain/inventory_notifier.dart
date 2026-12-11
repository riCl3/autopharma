import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/data/demo_sales_seed.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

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
  InventoryState({required this.items, required this.adjustments});

  final List<InventoryItem> items;
  final List<StockAdjustment> adjustments;

  int get totalMedicines => items.length;

  int get totalUsableUnits =>
      items.fold<int>(0, (sum, item) => sum + item.usableUnits);

  int get lowStockCount => items.where((i) => i.isLowStock).length;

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
    final items = await _repo.getInventoryItems();
    final adjustments = await _repo.getAdjustments();
    return InventoryState(items: items, adjustments: adjustments);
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
    await _repo.adjustStock(batchId: batchId, reason: reason, input: input);
    ref.invalidateSelf();
  }
}

final inventoryRepositoryProvider = Provider<InventoryRepository>((ref) {
  return InventoryRepositoryImpl(ref.watch(appDatabaseProvider));
});

final inventoryNotifierProvider =
    AsyncNotifierProvider<InventoryNotifier, InventoryState>(
      InventoryNotifier.new,
    );
