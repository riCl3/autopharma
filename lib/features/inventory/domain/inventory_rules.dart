import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/utils/date_utils.dart';

/// Reasons a stock adjustment can be recorded for.
enum StockAdjustmentReason {
  damaged('Damaged'),
  expired('Expired'),
  correction('Physical stock correction'),
  other('Other');

  const StockAdjustmentReason(this.label);

  final String label;

  /// Value persisted in the stock_adjustments table.
  String get dbValue => name;

  static StockAdjustmentReason? fromDbValue(String value) {
    for (final reason in StockAdjustmentReason.values) {
      if (reason.dbValue == value) return reason;
    }
    return null;
  }
}

/// True if the batch is expired: its expiry date is before today.
bool isBatchExpired(DateTime? expiry) {
  if (expiry == null) return false;
  return expiry.isBefore(DateUtils.startOfDay(DateTime.now()));
}

/// Whole days from today until [expiry]; `null` when [expiry] is `null`.
int? daysUntilExpiry(DateTime? expiry) {
  if (expiry == null) return null;
  final target = DateUtils.startOfDay(expiry);
  final today = DateUtils.startOfDay(DateTime.now());
  return target.difference(today).inDays;
}

/// True if the batch is not expired and expires within [withinDays] days.
bool isNearExpiry(InventoryBatchData batch, {int withinDays = 30}) {
  if (isBatchExpired(batch.expiryDate)) return false;
  final days = daysUntilExpiry(batch.expiryDate);
  return days != null && days >= 0 && days <= withinDays;
}

/// Usable (sellable) quantity of a batch. Expired batches contribute 0.
int usableQuantity(InventoryBatchData batch) {
  if (isBatchExpired(batch.expiryDate)) return 0;
  return batch.quantity;
}

/// Aggregated view of one medicine with all of its batches.
class InventoryItem {
  InventoryItem({required this.medicine, required this.batches});

  final Medicine medicine;
  final List<InventoryBatchData> batches;

  /// Sum of the raw quantities of all batches.
  int get totalUnits => batches.fold<int>(0, (sum, b) => sum + b.quantity);

  /// Sum of the usable (non-expired) quantities. This is the stock used for
  /// low-stock and out-of-stock calculations.
  int get usableUnits =>
      batches.fold<int>(0, (sum, b) => sum + usableQuantity(b));

  bool get isLowStock =>
      usableUnits > 0 && usableUnits <= medicine.lowStockThreshold;

  bool get isOutOfStock => usableUnits == 0;

  int get expiredBatchCount =>
      batches.where((b) => isBatchExpired(b.expiryDate)).length;

  int get nearExpiryBatchCount =>
      batches.where((b) => isNearExpiry(b, withinDays: 30)).length;
}
