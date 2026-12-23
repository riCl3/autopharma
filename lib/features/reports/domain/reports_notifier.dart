import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/customers/domain/customer_notifier.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/inventory/data/demo_sales_seed.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/purchases/data/purchases_seed.dart';
import 'package:autopharma/features/reports/data/reports_repository.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';
import 'package:autopharma/features/suppliers/data/suppliers_seed.dart';

/// Business logic for the analytics & reports module.
class ReportsNotifier extends AsyncNotifier<ReportsData> {
  DateTime? _from;
  DateTime? _to;
  String? _branchId;

  ReportsRepository get _repo => ref.read(reportsRepositoryProvider);

  String? _effectiveBranchId() {
    final user = ref.read(authNotifierProvider).asData?.value.currentUser;
    if (!BranchConstants.canAccessAllBranches(user)) {
      return BranchConstants.resolve(user?.assignedBranchId);
    }
    return _branchId;
  }

  @override
  Future<ReportsData> build() async {
    final db = ref.read(appDatabaseProvider);
    await seedInventoryIfEmpty(db);
    await seedDemoSalesIfEmpty(db);
    await seedSuppliersIfEmpty(db);
    await seedPurchasesIfEmpty(db);
    ref.watch(authNotifierProvider);
    return _repo.getAnalytics(
      from: _from,
      to: _to,
      branchId: _effectiveBranchId(),
    );
  }

  Future<void> setDateRange(DateTime from, DateTime to) async {
    _from = from;
    _to = to;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => _repo.getAnalytics(
        from: _from,
        to: _to,
        branchId: _effectiveBranchId(),
      ),
    );
  }

  Future<void> setBranchFilter(String? branchId) async {
    _branchId = branchId;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => _repo.getAnalytics(
        from: _from,
        to: _to,
        branchId: _effectiveBranchId(),
      ),
    );
  }
}

final reportsRepositoryProvider = Provider<ReportsRepository>((ref) {
  return ReportsRepository(
    ref.watch(saleRepositoryProvider),
    ref.watch(inventoryRepositoryProvider),
    ref.watch(customerRepositoryProvider),
    db: ref.watch(appDatabaseProvider),
  );
});

final reportsNotifierProvider =
    AsyncNotifierProvider<ReportsNotifier, ReportsData>(ReportsNotifier.new);
