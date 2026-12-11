import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/utils/date_utils.dart';
import 'package:autopharma/features/inventory/data/medicine_repository.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';

/// Aggregated snapshot for the dashboard. Reads across repositories.
class DashboardRepository {
  final MedicineRepository _medRepo;
  final SaleRepository _saleRepo;
  DashboardRepository(this._medRepo, this._saleRepo);

  Future<DashboardStats> getStats() async {
    final meds = await _medRepo.getAll();
    final sales = await _saleRepo.getAll();
    final lowStock = await _medRepo.getLowStock();
    final today = DateTime.now();
    final todaySales = sales.where((s) => DateUtils.isSameDay(s.saleDate, today));
    final totalRevenue = sales.fold(0, (sum, s) => sum + s.totalCents);
    final todayRevenue = todaySales.fold(0, (sum, s) => sum + s.totalCents);
    // Most urgent first: emptiest stock, then name for stable ordering.
    final lowStockSorted = [...lowStock]..sort((a, b) {
      final byStock = a.stock.compareTo(b.stock);
      return byStock != 0 ? byStock : a.name.compareTo(b.name);
    });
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
    return map.entries.map((e) => DailySale(date: DateTime.parse(e.key), cents: e.value)).toList()..sort((a, b) => a.date.compareTo(b.date));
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
