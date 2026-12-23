import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/data/demo_data_service.dart';
import 'package:autopharma/features/branches/domain/branch_notifier.dart';
import 'package:autopharma/features/customers/domain/customer_notifier.dart';
import 'package:autopharma/features/dashboard/data/dashboard_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/purchases/domain/purchase_notifier.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';

/// Business logic for the dashboard: aggregates stats + chart data.
class DashboardNotifier extends AsyncNotifier<DashboardViewState> {
  DashboardRepository get _repo => ref.read(dashboardRepositoryProvider);

  @override
  Future<DashboardViewState> build() async {
    // Seed demo catalogue/sales on a fresh install (no-ops afterwards).
    await DemoDataService(ref.read(appDatabaseProvider)).seedIfEmpty();
    final branchId = ref.watch(activeBranchIdProvider);
    final stats = await _repo.getStats(branchId: branchId);
    // Fetch the widest range once; the UI slices 7/14/30 days from it.
    final daily = await _repo.getDailySales(days: 30, branchId: branchId);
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
    ref.watch(inventoryRepositoryProvider),
    purchaseRepo: ref.watch(purchaseRepositoryProvider),
    customerRepo: ref.watch(customerRepositoryProvider),
    db: ref.watch(appDatabaseProvider),
  );
});

final dashboardNotifierProvider =
    AsyncNotifierProvider<DashboardNotifier, DashboardViewState>(
      DashboardNotifier.new,
    );
