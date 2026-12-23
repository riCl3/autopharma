import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/security/pin_hasher.dart';
import 'package:autopharma/features/employees/data/activity_logger.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';

/// Contract for staff accounts, role permissions, credentials, and audit logs.
abstract class EmployeeRepository {
  Future<Employee> seedDefaultOwnerIfEmpty();
  Future<List<Employee>> getAll();
  Future<List<Employee>> getActive();
  Future<Employee?> getById(String id);
  Future<Employee?> getByUsername(String username);

  Future<Employee> createEmployee({
    required String name,
    required String username,
    String? phone,
    String? email,
    required EmployeeRole role,
    required String pin,
    PermissionPreset? permissions,
    String? assignedBranchId,
    bool allBranchesAccess = false,
    Employee? actor,
  });

  Future<Employee> updateEmployee({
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
    Employee? actor,
  });

  Future<void> setActive(String id, bool isActive, {Employee? actor});

  Future<Employee> authenticate(String username, String pin);

  /// Verifies an override PIN against active users with [canDiscount] OR
  /// the fallback `storeSettings.managerOverrideCode`.
  Future<Employee?> verifyManagerOverride(String pin);

  Future<List<ActivityLog>> getActivityLogs({
    String? employeeId,
    String? entityType,
    DateTime? from,
    DateTime? to,
    int limit = 200,
  });
}

class EmployeeRepositoryImpl implements EmployeeRepository {
  EmployeeRepositoryImpl(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  static const String defaultOwnerId = 'emp-owner';
  static const String defaultOwnerPin = '1234';

  @override
  Future<Employee> seedDefaultOwnerIfEmpty() async {
    final existing = await getAll();
    if (existing.isNotEmpty) {
      return existing.firstWhere(
        (e) => e.isActive && e.role == EmployeeRole.owner.dbValue,
        orElse: () => existing.first,
      );
    }
    const perms = PermissionPreset(
      canBill: true,
      canDiscount: true,
      canReturn: true,
      canPurchase: true,
      canAdjustStock: true,
      canViewReports: true,
      canManageUsers: true,
      canManageSettings: true,
    );
    final now = DateTime.now();
    await _db.into(_db.employees).insert(
      EmployeesCompanion.insert(
        id: defaultOwnerId,
        name: 'Store Owner',
        username: 'owner',
        role: Value(EmployeeRole.owner.dbValue),
        pinHash: PinHasher.hash(defaultOwnerPin),
        isActive: const Value(true),
        canBill: Value(perms.canBill),
        canDiscount: Value(perms.canDiscount),
        canReturn: Value(perms.canReturn),
        canPurchase: Value(perms.canPurchase),
        canAdjustStock: Value(perms.canAdjustStock),
        canViewReports: Value(perms.canViewReports),
        canManageUsers: Value(perms.canManageUsers),
        canManageSettings: Value(perms.canManageSettings),
        createdAt: Value(now),
        updatedAt: Value(now),
      ),
    );
    return (await getById(defaultOwnerId))!;
  }

  @override
  Future<List<Employee>> getAll() async {
    final rows = await _db.select(_db.employees).get();
    rows.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return rows;
  }

  @override
  Future<List<Employee>> getActive() async {
    final rows = await (_db.select(
      _db.employees,
    )..where((e) => e.isActive.equals(true))).get();
    rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return rows;
  }

  @override
  Future<Employee?> getById(String id) => (_db.select(
    _db.employees,
  )..where((e) => e.id.equals(id))).getSingleOrNull();

  @override
  Future<Employee?> getByUsername(String username) {
    final normalized = username.trim().toLowerCase();
    return (_db.select(
      _db.employees,
    )..where((e) => e.username.equals(normalized))).getSingleOrNull();
  }

  void _validateCommon({
    required String name,
    required String username,
    String? pin,
    required bool requirePin,
  }) {
    if (name.trim().isEmpty) {
      throw ValidationException('Employee name is required');
    }
    final u = username.trim().toLowerCase();
    if (u.length < 2 || !RegExp(r'^[a-z0-9._-]+$').hasMatch(u)) {
      throw ValidationException(
        'Username must be at least 2 characters (letters, digits, ., _, -)',
      );
    }
    if (requirePin || (pin != null && pin.isNotEmpty)) {
      if (pin == null || pin.trim().length < 4) {
        throw ValidationException('PIN / password must be at least 4 characters');
      }
    }
  }

  @override
  Future<Employee> createEmployee({
    required String name,
    required String username,
    String? phone,
    String? email,
    required EmployeeRole role,
    required String pin,
    PermissionPreset? permissions,
    String? assignedBranchId,
    bool allBranchesAccess = false,
    Employee? actor,
  }) async {
    _validateCommon(
      name: name,
      username: username,
      pin: pin,
      requirePin: true,
    );
    final normUser = username.trim().toLowerCase();
    final dup = await getByUsername(normUser);
    if (dup != null) {
      throw ValidationException('Username "$normUser" is already in use');
    }
    final perms = permissions ?? role.defaultPermissions;
    final id = _uuid.v4();
    final now = DateTime.now();

    await _db.transaction(() async {
      await _db.into(_db.employees).insert(
        EmployeesCompanion.insert(
          id: id,
          name: name.trim(),
          username: normUser,
          phone: Value(_cleanOptional(phone)),
          email: Value(_cleanOptional(email)),
          role: Value(role.dbValue),
          pinHash: PinHasher.hash(pin.trim()),
          isActive: const Value(true),
          canBill: Value(perms.canBill),
          canDiscount: Value(perms.canDiscount),
          canReturn: Value(perms.canReturn),
          canPurchase: Value(perms.canPurchase),
          canAdjustStock: Value(perms.canAdjustStock),
          canViewReports: Value(perms.canViewReports),
          canManageUsers: Value(perms.canManageUsers),
          canManageSettings: Value(perms.canManageSettings),
          assignedBranchId: Value(
            role == EmployeeRole.owner
                ? null
                : _cleanOptional(assignedBranchId),
          ),
          allBranchesAccess: Value(
            role == EmployeeRole.owner ? true : allBranchesAccess,
          ),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );
      await ActivityLogger.record(
        _db,
        actor: actor,
        action: 'employee.created',
        entityType: 'employee',
        entityId: id,
        summary: 'Created ${role.label} account: ${name.trim()} (@$normUser)',
      );
    });

    return (await getById(id))!;
  }

  @override
  Future<Employee> updateEmployee({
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
    Employee? actor,
  }) async {
    final existing = await getById(id);
    if (existing == null) throw DatabaseException('Employee not found');

    _validateCommon(
      name: name,
      username: username,
      pin: newPin,
      requirePin: false,
    );
    final normUser = username.trim().toLowerCase();
    final dup = await getByUsername(normUser);
    if (dup != null && dup.id != id) {
      throw ValidationException('Username "$normUser" is already in use');
    }

    final targetActive = isActive ?? existing.isActive;
    final perms = permissions ?? role.defaultPermissions;

    // Prevent locking out the store by removing the last active Owner.
    if (existing.role == EmployeeRole.owner.dbValue &&
        (role != EmployeeRole.owner || !targetActive || !perms.canManageUsers)) {
      final owners = await (_db.select(_db.employees)
            ..where(
              (e) =>
                  e.role.equals(EmployeeRole.owner.dbValue) &
                  e.isActive.equals(true),
            ))
          .get();
      if (owners.length <= 1 && owners.any((o) => o.id == id)) {
        throw ValidationException(
          'At least one active Owner with user management access is required',
        );
      }
    }

    await _db.transaction(() async {
      await (_db.update(_db.employees)..where((e) => e.id.equals(id))).write(
        EmployeesCompanion(
          name: Value(name.trim()),
          username: Value(normUser),
          phone: Value(_cleanOptional(phone)),
          email: Value(_cleanOptional(email)),
          role: Value(role.dbValue),
          pinHash: (newPin != null && newPin.trim().isNotEmpty)
              ? Value(PinHasher.hash(newPin.trim()))
              : const Value.absent(),
          isActive: Value(targetActive),
          canBill: Value(perms.canBill),
          canDiscount: Value(perms.canDiscount),
          canReturn: Value(perms.canReturn),
          canPurchase: Value(perms.canPurchase),
          canAdjustStock: Value(perms.canAdjustStock),
          canViewReports: Value(perms.canViewReports),
          canManageUsers: Value(perms.canManageUsers),
          canManageSettings: Value(perms.canManageSettings),
          assignedBranchId: Value(
            role == EmployeeRole.owner
                ? null
                : _cleanOptional(assignedBranchId),
          ),
          allBranchesAccess: Value(
            role == EmployeeRole.owner
                ? true
                : (allBranchesAccess ?? existing.allBranchesAccess),
          ),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await ActivityLogger.record(
        _db,
        actor: actor,
        action: 'employee.updated',
        entityType: 'employee',
        entityId: id,
        summary: 'Updated ${name.trim()} (@$normUser) • ${role.label}',
      );
    });

    return (await getById(id))!;
  }

  @override
  Future<void> setActive(String id, bool isActive, {Employee? actor}) async {
    final existing = await getById(id);
    if (existing == null) throw DatabaseException('Employee not found');
    if (!isActive && existing.role == EmployeeRole.owner.dbValue) {
      final activeOwners = await (_db.select(_db.employees)
            ..where(
              (e) =>
                  e.role.equals(EmployeeRole.owner.dbValue) &
                  e.isActive.equals(true),
            ))
          .get();
      if (activeOwners.length <= 1 && activeOwners.any((o) => o.id == id)) {
        throw ValidationException('Cannot deactivate the last active Owner');
      }
    }

    await _db.transaction(() async {
      await (_db.update(_db.employees)..where((e) => e.id.equals(id))).write(
        EmployeesCompanion(
          isActive: Value(isActive),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await ActivityLogger.record(
        _db,
        actor: actor,
        action: isActive ? 'employee.activated' : 'employee.deactivated',
        entityType: 'employee',
        entityId: id,
        summary:
            '${isActive ? 'Activated' : 'Deactivated'} ${existing.name} (@${existing.username})',
      );
    });
  }

  @override
  Future<Employee> authenticate(String username, String pin) async {
    final normUser = username.trim().toLowerCase();
    if (normUser.isEmpty || pin.trim().isEmpty) {
      throw ValidationException('Enter username and PIN / password');
    }
    final emp = await getByUsername(normUser);
    if (emp == null || !PinHasher.verify(pin.trim(), emp.pinHash)) {
      throw ValidationException('Invalid username or PIN');
    }
    if (!emp.isActive) {
      throw ValidationException(
        'This account is deactivated. Ask an owner to reactivate it.',
      );
    }
    final now = DateTime.now();
    await (_db.update(_db.employees)..where((e) => e.id.equals(emp.id))).write(
      EmployeesCompanion(lastLoginAt: Value(now)),
    );
    await ActivityLogger.record(
      _db,
      actor: emp,
      action: 'auth.login',
      entityType: 'auth',
      entityId: emp.id,
      summary: 'Signed in as ${emp.name} (${EmployeeRole.fromDb(emp.role).label})',
    );
    return (await getById(emp.id))!;
  }

  @override
  Future<Employee?> verifyManagerOverride(String pin) async {
    final trimmed = pin.trim();
    if (trimmed.isEmpty) return null;

    final activeStaff = await getActive();
    for (final emp in activeStaff) {
      if ((emp.canDiscount ||
              emp.role == EmployeeRole.owner.dbValue ||
              emp.role == EmployeeRole.manager.dbValue) &&
          PinHasher.verify(trimmed, emp.pinHash)) {
        return emp;
      }
    }

    // Fallback: StoreSettings.managerOverrideCode (legacy code).
    final settings = await (_db.select(
      _db.storeSettings,
    )..where((s) => s.id.equals('default'))).getSingleOrNull();
    if (settings != null && trimmed == settings.managerOverrideCode.trim()) {
      return activeStaff.firstWhere(
        (e) => e.role == EmployeeRole.owner.dbValue,
        orElse: () => activeStaff.first,
      );
    }
    return null;
  }

  @override
  Future<List<ActivityLog>> getActivityLogs({
    String? employeeId,
    String? entityType,
    DateTime? from,
    DateTime? to,
    int limit = 200,
  }) async {
    final query = _db.select(_db.activityLogs);
    if (employeeId != null && employeeId.isNotEmpty) {
      query.where((a) => a.employeeId.equals(employeeId));
    }
    if (entityType != null && entityType.isNotEmpty) {
      query.where((a) => a.entityType.equals(entityType));
    }
    if (from != null) {
      query.where((a) => a.createdAt.isBiggerOrEqualValue(from));
    }
    if (to != null) {
      query.where((a) => a.createdAt.isSmallerOrEqualValue(to));
    }
    query.orderBy([(a) => OrderingTerm.desc(a.createdAt)]);
    query.limit(limit);
    return query.get();
  }

  String? _cleanOptional(String? v) {
    if (v == null) return null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }
}
