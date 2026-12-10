import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:autopharma/features/dashboard/data/dashboard_repository.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';

/// Business logic for the dashboard: aggregates stats + chart data.
class DashboardNotifier extends AsyncNotifier<DashboardViewState> {
  DashboardRepository get _repo => ref.read(dashboardRepositoryProvider);

  @override
  Future<DashboardViewState> build() async {
    final stats = await _repo.getStats();
    final daily = await _repo.getDailySales();
    return DashboardViewState(stats: stats, daily: daily);
  }
}

class DashboardViewState {
  final DashboardStats stats;
  final List<DailySale> daily;
  DashboardViewState({required this.stats, required this.daily});
}

final dashboardRepositoryProvider = Provider<DashboardRepository>((ref) {
  return DashboardRepository(
    ref.watch(medicineRepositoryProvider),
    ref.watch(saleRepositoryProvider),
  );
});

final dashboardNotifierProvider =
    AsyncNotifierProvider<DashboardNotifier, DashboardViewState>(DashboardNotifier.new);
