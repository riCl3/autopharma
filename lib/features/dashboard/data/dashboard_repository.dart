import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/utils/date_utils.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/data/medicine_repository.dart';
import 'package:autopharma/features/inventory/domain/low_stock_service.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';

/// Aggregated snapshot for the dashboard. Reads across repositories.
class DashboardRepository {
  final MedicineRepository _medRepo;
  final SaleRepository _saleRepo;
  final InventoryRepository _inventoryRepo;
  DashboardRepository(this._medRepo, this._saleRepo, this._inventoryRepo);

  Future<DashboardStats> getStats() async {
    final meds = await _medRepo.getAll();
    final sales = await _saleRepo.getAll();
    // Shared low-stock implementation (plan B7): usable stock vs minimum.
    final items = await _inventoryRepo.getInventoryItems();
    final lowStock = LowStockService.alertsForItems(
      items,
    ).map((a) => a.medicine).toList();
    final today = DateTime.now();
    final todaySales = sales.where(
      (s) => DateUtils.isSameDay(s.saleDate, today),
    );
    final totalRevenue = sales.fold(0, (sum, s) => sum + s.totalCents);
    final todayRevenue = todaySales.fold(0, (sum, s) => sum + s.totalCents);
    // Alerts come back most-urgent-first (emptiest usable stock, then name).
    final lowStockSorted = lowStock;
    return DashboardStats(
      totalMedicines: meds.length,
      lowStockCount: lowStock.length,
      lowStockMedicines: lowStockSorted,
      totalSalesCount: sales.length,
      todaySalesCount: todaySales.length,
      totalRevenueCents: totalRevenue,
      todayRevenueCents: todayRevenue,
      recentSales: sales.take(5).toList(),
    );
  }

  /// Daily revenue for the last [days] days (oldest first).
  Future<List<DailySale>> getDailySales({int days = 7}) async {
    final sales = await _saleRepo.getAll();
    final now = DateTime.now();
    final map = <String, int>{};
    for (var i = days - 1; i >= 0; i--) {
      final d = DateUtils.startOfDay(now.subtract(Duration(days: i)));
      map[DateUtils.iso(d)] = 0;
    }
    for (final s in sales) {
      final key = DateUtils.iso(DateUtils.startOfDay(s.saleDate));
      if (map.containsKey(key)) {
        map[key] = (map[key] ?? 0) + s.totalCents;
      }
    }
    return map.entries
        .map((e) => DailySale(date: DateTime.parse(e.key), cents: e.value))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }
}

class DashboardStats {
  final int totalMedicines;
  final int lowStockCount;

  /// Medicines at/below threshold, emptiest first (for the attention list).
  final List<Medicine> lowStockMedicines;
  final int totalSalesCount;
  final int todaySalesCount;
  final int totalRevenueCents;
  final int todayRevenueCents;

  /// Most recent sales, newest first (repository returns them sorted desc).
  final List<Sale> recentSales;
  DashboardStats({
    required this.totalMedicines,
    required this.lowStockCount,
    required this.lowStockMedicines,
    required this.totalSalesCount,
    required this.todaySalesCount,
    required this.totalRevenueCents,
    required this.todayRevenueCents,
    required this.recentSales,
  });
}

class DailySale {
  final DateTime date;
  final int cents;
  DailySale({required this.date, required this.cents});
}
