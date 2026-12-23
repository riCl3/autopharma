import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/branches/data/branch_repository.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_notifier.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/notifications/domain/notifications_notifier.dart';

final branchRepositoryProvider = Provider<BranchRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return BranchRepositoryImpl(db, InventoryRepositoryImpl(db));
});

/// Currently selected operating outlet/branch across POS, Inventory, Purchases,
/// and Dashboard. Branch-pinned employees are automatically locked to their
/// assigned branch (§14).
class ActiveBranchNotifier extends Notifier<String> {
  String _selected = BranchConstants.mainBranchId;

  @override
  String build() {
    final user = ref.watch(authNotifierProvider).asData?.value.currentUser;
    if (!BranchConstants.canAccessAllBranches(user)) {
      return BranchConstants.resolve(user?.assignedBranchId);
    }
    return _selected;
  }

  void setBranch(String branchId) {
    final user = ref.read(authNotifierProvider).asData?.value.currentUser;
    if (!BranchConstants.canAccessBranch(user, branchId)) {
      throw ValidationException(
        'Your account does not have permission to switch to that branch',
      );
    }
    _selected = BranchConstants.resolve(branchId);
    state = _selected;
  }
}

final activeBranchIdProvider = NotifierProvider<ActiveBranchNotifier, String>(
  ActiveBranchNotifier.new,
);

class BranchesNotifier extends AsyncNotifier<List<Branch>> {
  BranchRepository get _repo => ref.read(branchRepositoryProvider);
  Employee? get _actor =>
      ref.read(authNotifierProvider).asData?.value.currentUser;

  @override
  Future<List<Branch>> build() async {
    await _repo.seedDefaultBranchIfEmpty();
    return _repo.getAll();
  }

  Future<void> createBranch({
    required String name,
    required String code,
    String? address,
    String? phone,
    String? gstin,
  }) async {
    await _repo.createBranch(
      name: name,
      code: code,
      address: address,
      phone: phone,
      gstin: gstin,
      actor: _actor,
    );
    ref.invalidateSelf();
    ref.invalidate(branchMetricsProvider);
    ref.invalidate(activityLogNotifierProvider);
  }

  Future<void> updateBranch({
    required String id,
    required String name,
    required String code,
    String? address,
    String? phone,
    String? gstin,
    bool? isActive,
  }) async {
    await _repo.updateBranch(
      id: id,
      name: name,
      code: code,
      address: address,
      phone: phone,
      gstin: gstin,
      isActive: isActive,
      actor: _actor,
    );
    ref.invalidateSelf();
    ref.invalidate(branchMetricsProvider);
    ref.invalidate(activityLogNotifierProvider);
  }

  Future<void> setActive(String id, bool isActive) async {
    await _repo.setActive(id, isActive, actor: _actor);
    ref.invalidateSelf();
    ref.invalidate(branchMetricsProvider);
    ref.invalidate(activityLogNotifierProvider);
  }
}

final branchesNotifierProvider =
    AsyncNotifierProvider<BranchesNotifier, List<Branch>>(BranchesNotifier.new);

class StockTransfersNotifier extends AsyncNotifier<List<StockTransferWithDetails>> {
  BranchRepository get _repo => ref.read(branchRepositoryProvider);
  Employee? get _actor =>
      ref.read(authNotifierProvider).asData?.value.currentUser;

  @override
  Future<List<StockTransferWithDetails>> build() => _repo.getTransfers();

  Future<StockTransfer> transferStock({
    required String fromBranchId,
    required String toBranchId,
    required List<BranchTransferLineInput> lines,
    String? notes,
  }) async {
    final created = await _repo.transferStock(
      fromBranchId: fromBranchId,
      toBranchId: toBranchId,
      lines: lines,
      notes: notes,
      actor: _actor,
    );
    ref.invalidateSelf();
    ref.invalidate(branchMetricsProvider);
    ref.invalidate(inventoryNotifierProvider);
    ref.invalidate(notificationsNotifierProvider);
    ref.invalidate(activityLogNotifierProvider);
    return created;
  }
}

final stockTransfersNotifierProvider =
    AsyncNotifierProvider<
      StockTransfersNotifier,
      List<StockTransferWithDetails>
    >(StockTransfersNotifier.new);

final branchMetricsProvider = FutureProvider<List<BranchMetrics>>((ref) {
  ref.watch(branchesNotifierProvider);
  ref.watch(inventoryNotifierProvider);
  return ref.read(branchRepositoryProvider).getBranchMetrics();
});
