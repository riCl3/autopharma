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
    return DashboardStats(
      totalMedicines: meds.length,
      lowStockCount: lowStock.length,
      totalSalesCount: sales.length,
      totalRevenueCents: totalRevenue,
      todayRevenueCents: todayRevenue,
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
  final int totalSalesCount;
  final int totalRevenueCents;
  final int todayRevenueCents;
  DashboardStats({
    required this.totalMedicines,
    required this.lowStockCount,
    required this.totalSalesCount,
    required this.totalRevenueCents,
    required this.todayRevenueCents,
  });
}

class DailySale {
  final DateTime date;
  final int cents;
  DailySale({required this.date, required this.cents});
}
