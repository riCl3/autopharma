import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/features/customers/domain/customer_notifier.dart';
import 'package:autopharma/features/inventory/data/demo_sales_seed.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/reports/data/reports_repository.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';

/// Business logic for the analytics page: aggregates the last
/// [reportsWindowDays] days of sales plus current inventory/customer state.
class ReportsNotifier extends AsyncNotifier<ReportsData> {
  ReportsRepository get _repo => ref.read(reportsRepositoryProvider);

  @override
  Future<ReportsData> build() async {
    // Make sure the seeded catalogue + demo sales exist before aggregating.
    await seedInventoryIfEmpty(ref.read(appDatabaseProvider));
    await seedDemoSalesIfEmpty(ref.read(appDatabaseProvider));
    return _repo.getAnalytics();
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }
}

final reportsRepositoryProvider = Provider<ReportsRepository>((ref) {
  return ReportsRepository(
    ref.watch(saleRepositoryProvider),
    ref.watch(inventoryRepositoryProvider),
    ref.watch(customerRepositoryProvider),
  );
});

final reportsNotifierProvider =
    AsyncNotifierProvider<ReportsNotifier, ReportsData>(ReportsNotifier.new);
