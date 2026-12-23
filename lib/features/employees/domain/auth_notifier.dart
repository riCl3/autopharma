import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/employees/data/activity_logger.dart';
import 'package:autopharma/features/employees/data/employee_repository.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/settings/domain/settings_notifier.dart';

/// Current authenticated employee session & lock state (§11 & §13).
class AuthSessionState {
  const AuthSessionState({
    required this.currentUser,
    required this.isLocked,
    required this.requireLogin,
  });

  final Employee? currentUser;
  final bool isLocked;
  final bool requireLogin;

  bool can(AppPermission permission) => permission.isGranted(currentUser);
}

final employeeRepositoryProvider = Provider<EmployeeRepository>((ref) {
  return EmployeeRepositoryImpl(ref.watch(appDatabaseProvider));
});

class AuthNotifier extends AsyncNotifier<AuthSessionState> {
  EmployeeRepository get _repo => ref.read(employeeRepositoryProvider);

  @override
  Future<AuthSessionState> build() async {
    final owner = await _repo.seedDefaultOwnerIfEmpty();
    final settings = await ref.read(settingsRepositoryProvider).getSettings();
    if (settings.requireLogin) {
      return const AuthSessionState(
        currentUser: null,
        isLocked: true,
        requireLogin: true,
      );
    }
    return AuthSessionState(
      currentUser: owner,
      isLocked: false,
      requireLogin: false,
    );
  }

  Future<void> login(String username, String pin) async {
    final user = await _repo.authenticate(username, pin);
    final reqLogin = state.asData?.value.requireLogin ?? false;
    state = AsyncValue.data(
      AuthSessionState(
        currentUser: user,
        isLocked: false,
        requireLogin: reqLogin,
      ),
    );
  }

  Future<void> switchUser(String username, String pin) => login(username, pin);

  Future<void> lockSession() async {
    final current = state.asData?.value;
    if (current?.currentUser != null) {
      await ActivityLogger.record(
        ref.read(appDatabaseProvider),
        actor: current!.currentUser,
        action: 'auth.lock',
        entityType: 'auth',
        entityId: current.currentUser!.id,
        summary: 'Locked session / signed out (${current.currentUser!.name})',
      );
    }
    state = AsyncValue.data(
      AuthSessionState(
        currentUser: null,
        isLocked: true,
        requireLogin: current?.requireLogin ?? false,
      ),
    );
  }

  Future<void> refreshSessionUser() async {
    final current = state.asData?.value;
    if (current == null || current.currentUser == null) return;
    final fresh = await _repo.getById(current.currentUser!.id);
    if (fresh == null || !fresh.isActive) {
      await lockSession();
      return;
    }
    state = AsyncValue.data(
      AuthSessionState(
        currentUser: fresh,
        isLocked: false,
        requireLogin: current.requireLogin,
      ),
    );
  }
}

final authNotifierProvider =
    AsyncNotifierProvider<AuthNotifier, AuthSessionState>(AuthNotifier.new);
