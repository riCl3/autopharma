import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

/// A purchase line that still has returnable units for an expiring/expired batch.
class ReturnablePurchaseOption {
  const ReturnablePurchaseOption({
    required this.purchaseId,
    required this.purchaseDocNumber,
    required this.purchaseItemId,
    required this.supplierId,
    required this.supplierName,
    required this.returnableQuantity,
  });

  final String purchaseId;
  final String purchaseDocNumber;
  final String purchaseItemId;
  final String supplierId;
  final String supplierName;
  final int returnableQuantity;
}

/// One expiring or expired batch with return-eligibility metadata.
class ExpiryBatchEntry {
  const ExpiryBatchEntry({
    required this.item,
    required this.batch,
    required this.daysLeft,
    required this.isExpired,
    required this.stockCostCents,
    required this.returnOptions,
  });

  final InventoryItem item;
  final InventoryBatchData batch;
  final int daysLeft;
  final bool isExpired;
  final int stockCostCents;
  final List<ReturnablePurchaseOption> returnOptions;

  Medicine get medicine => item.medicine;
  bool get isReturnEligible => returnOptions.isNotEmpty;
  int get totalReturnableUnits {
    final sum = returnOptions.fold<int>(
      0,
      (s, o) => s + o.returnableQuantity,
    );
    return sum < batch.quantity ? sum : batch.quantity;
  }
}

/// Aggregated snapshot for Expiry Management (§9).
class ExpirySnapshot {
  const ExpirySnapshot({required this.entries});

  /// All batches with quantity > 0 and expiry <= 90 days (incl. already expired),
  /// ordered most-expired / soonest-expiring first.
  final List<ExpiryBatchEntry> entries;

  List<ExpiryBatchEntry> get expired =>
      entries.where((e) => e.isExpired).toList();
  List<ExpiryBatchEntry> get within30 =>
      entries.where((e) => !e.isExpired && e.daysLeft <= 30).toList();
  List<ExpiryBatchEntry> get within60 =>
      entries.where((e) => !e.isExpired && e.daysLeft <= 60).toList();
  List<ExpiryBatchEntry> get within90 =>
      entries.where((e) => !e.isExpired && e.daysLeft <= 90).toList();
  List<ExpiryBatchEntry> get returnEligible =>
      entries.where((e) => e.isReturnEligible).toList();

  int get expiredUnits => expired.fold<int>(0, (s, e) => s + e.batch.quantity);
  int get expiredCostCents =>
      expired.fold<int>(0, (s, e) => s + e.stockCostCents);
  int get returnEligibleUnits =>
      returnEligible.fold<int>(0, (s, e) => s + e.totalReturnableUnits);
}

/// Reads expiring/expired batches and matches each against purchase history to
/// determine supplier-return eligibility (§9).
class ExpiryRepository {
  ExpiryRepository(this._db, this._inventory);

  final AppDatabase _db;
  final InventoryRepository _inventory;

  Future<ExpirySnapshot> getSnapshot({int horizonDays = 90}) async {
    final items = await _inventory.getInventoryItems();
    final purchases = await _db.select(_db.purchases).get();
    final purchaseItems = await _db.select(_db.purchaseItems).get();
    final returnItems = await _db.select(_db.purchaseReturnItems).get();
    final suppliers = await _db.select(_db.suppliers).get();

    final purchaseById = {for (final p in purchases) p.id: p};
    final supplierNames = {for (final s in suppliers) s.id: s.name};

    final returnedByPurchaseItem = <String, int>{};
    for (final r in returnItems) {
      returnedByPurchaseItem[r.purchaseItemId] =
          (returnedByPurchaseItem[r.purchaseItemId] ?? 0) + r.quantity;
    }

    final entries = <ExpiryBatchEntry>[];
    for (final item in items) {
      for (final batch in item.batches) {
        if (batch.quantity <= 0 || batch.expiryDate == null) continue;
        final days = daysUntilExpiry(batch.expiryDate)!;
        final expired = isBatchExpired(batch.expiryDate);
        if (!expired && days > horizonDays) continue;

        final unitCost =
            batch.purchasePriceCents ?? item.medicine.purchasePriceCents ?? 0;
        final stockCost = unitCost * batch.quantity;

        final matchingPurchaseItems = purchaseItems.where((pi) {
          if (pi.batchId != null && pi.batchId == batch.id) return true;
          return pi.medicineId == batch.medicineId &&
              pi.batchNumber == batch.batchNumber;
        });

        final options = <ReturnablePurchaseOption>[];
        for (final pi in matchingPurchaseItems) {
          final remaining =
              pi.quantity - (returnedByPurchaseItem[pi.id] ?? 0);
          if (remaining <= 0) continue;
          final capped = remaining < batch.quantity
              ? remaining
              : batch.quantity;
          final purchase = purchaseById[pi.purchaseId];
          if (purchase == null) continue;
          options.add(
            ReturnablePurchaseOption(
              purchaseId: purchase.id,
              purchaseDocNumber: purchase.docNumber,
              purchaseItemId: pi.id,
              supplierId: purchase.supplierId,
              supplierName:
                  supplierNames[purchase.supplierId] ?? 'Unknown supplier',
              returnableQuantity: capped,
            ),
          );
        }

        entries.add(
          ExpiryBatchEntry(
            item: item,
            batch: batch,
            daysLeft: days,
            isExpired: expired,
            stockCostCents: stockCost,
            returnOptions: options,
          ),
        );
      }
    }

    entries.sort((a, b) {
      final byDays = a.daysLeft.compareTo(b.daysLeft);
      return byDays != 0 ? byDays : a.medicine.name.compareTo(b.medicine.name);
    });

    return ExpirySnapshot(entries: entries);
  }
}
