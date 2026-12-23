import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/employees/data/employee_repository.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';

class EmployeeListNotifier extends AsyncNotifier<List<Employee>> {
  EmployeeRepository get _repo => ref.read(employeeRepositoryProvider);
  Employee? get _actor =>
      ref.read(authNotifierProvider).asData?.value.currentUser;

  @override
  Future<List<Employee>> build() async {
    await _repo.seedDefaultOwnerIfEmpty();
    return _repo.getAll();
  }

  Future<void> createEmployee({
    required String name,
    required String username,
    String? phone,
    String? email,
    required EmployeeRole role,
    required String pin,
    PermissionPreset? permissions,
    String? assignedBranchId,
    bool allBranchesAccess = false,
  }) async {
    await _repo.createEmployee(
      name: name,
      username: username,
      phone: phone,
      email: email,
      role: role,
      pin: pin,
      permissions: permissions,
      assignedBranchId: assignedBranchId,
      allBranchesAccess: allBranchesAccess,
      actor: _actor,
    );
    ref.invalidateSelf();
    ref.invalidate(activityLogNotifierProvider);
  }

  Future<void> updateEmployee({
    required String id,
    required String name,
    required String username,
    String? phone,
    String? email,
    required EmployeeRole role,
    PermissionPreset? permissions,
    String? newPin,
    bool? isActive,
    String? assignedBranchId,
    bool? allBranchesAccess,
  }) async {
    await _repo.updateEmployee(
      id: id,
      name: name,
      username: username,
      phone: phone,
      email: email,
      role: role,
      permissions: permissions,
      newPin: newPin,
      isActive: isActive,
      assignedBranchId: assignedBranchId,
      allBranchesAccess: allBranchesAccess,
      actor: _actor,
    );
    ref.invalidateSelf();
    await ref.read(authNotifierProvider.notifier).refreshSessionUser();
    ref.invalidate(activityLogNotifierProvider);
  }

  Future<void> setActive(String id, bool isActive) async {
    await _repo.setActive(id, isActive, actor: _actor);
    ref.invalidateSelf();
    await ref.read(authNotifierProvider.notifier).refreshSessionUser();
    ref.invalidate(activityLogNotifierProvider);
  }
}

final employeeListNotifierProvider =
    AsyncNotifierProvider<EmployeeListNotifier, List<Employee>>(
      EmployeeListNotifier.new,
    );

class ActivityLogFilter {
  const ActivityLogFilter({this.employeeId, this.entityType});

  final String? employeeId;
  final String? entityType;
}

class ActivityLogNotifier extends AsyncNotifier<List<ActivityLog>> {
  ActivityLogFilter _filter = const ActivityLogFilter();
  ActivityLogFilter get filter => _filter;

  @override
  Future<List<ActivityLog>> build() async {
    final repo = ref.read(employeeRepositoryProvider);
    return repo.getActivityLogs(
      employeeId: _filter.employeeId,
      entityType: _filter.entityType,
    );
  }

  Future<void> applyFilter({String? employeeId, String? entityType}) async {
    _filter = ActivityLogFilter(employeeId: employeeId, entityType: entityType);
    state = const AsyncValue.loading();
    final repo = ref.read(employeeRepositoryProvider);
    state = await AsyncValue.guard(
      () => repo.getActivityLogs(
        employeeId: _filter.employeeId,
        entityType: _filter.entityType,
      ),
    );
  }
}

final activityLogNotifierProvider =
    AsyncNotifierProvider<ActivityLogNotifier, List<ActivityLog>>(
      ActivityLogNotifier.new,
    );
