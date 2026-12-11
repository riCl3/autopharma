import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

/// One low-stock alert: usable stock at or below the medicine's minimum,
/// with the shortfall that purchasing needs to cover (plan B7).
class LowStockAlert {
  const LowStockAlert({
    required this.medicine,
    required this.usableUnits,
    required this.minStockLevel,
  });

  final Medicine medicine;

  /// Usable (non-expired) units across all batches.
  final int usableUnits;
  final int minStockLevel;

  /// Units needed to reach the minimum level.
  int get shortfall => minStockLevel - usableUnits;

  bool get isOutOfStock => usableUnits == 0;
}

/// Single low-stock implementation shared by the inventory page and the
/// dashboard (plan B7). Based on usable stock only — expired units never
/// count towards the minimum level.
class LowStockService {
  LowStockService._();

  /// True when [item] needs restocking: usable stock at or below its
  /// minimum level (and a minimum above zero is configured).
  static bool isLowStock(InventoryItem item) =>
      item.medicine.minStockLevel > 0 &&
      item.usableUnits <= item.medicine.minStockLevel;

  /// All low-stock alerts for [items], emptiest first (then by name).
  static List<LowStockAlert> alertsForItems(List<InventoryItem> items) {
    final alerts = [
      for (final item in items)
        if (isLowStock(item))
          LowStockAlert(
            medicine: item.medicine,
            usableUnits: item.usableUnits,
            minStockLevel: item.medicine.minStockLevel,
          ),
    ];
    alerts.sort((a, b) {
      final byStock = a.usableUnits.compareTo(b.usableUnits);
      return byStock != 0
          ? byStock
          : a.medicine.name.compareTo(b.medicine.name);
    });
    return alerts;
  }

  static int countForItems(List<InventoryItem> items) =>
      alertsForItems(items).length;
}
