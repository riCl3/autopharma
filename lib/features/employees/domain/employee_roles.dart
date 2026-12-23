import 'package:autopharma/core/database/app_database.dart';

/// Fixed pharmacy roles supported by Stage 5 (§11).
enum EmployeeRole {
  owner('owner', 'Owner'),
  manager('manager', 'Manager'),
  pharmacist('pharmacist', 'Pharmacist'),
  cashier('cashier', 'Cashier');

  const EmployeeRole(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static EmployeeRole fromDb(String value) => switch (value) {
    'owner' => EmployeeRole.owner,
    'manager' => EmployeeRole.manager,
    'pharmacist' => EmployeeRole.pharmacist,
    _ => EmployeeRole.cashier,
  };

  PermissionPreset get defaultPermissions => switch (this) {
    EmployeeRole.owner => const PermissionPreset(
      canBill: true,
      canDiscount: true,
      canReturn: true,
      canPurchase: true,
      canAdjustStock: true,
      canViewReports: true,
      canManageUsers: true,
      canManageSettings: true,
    ),
    EmployeeRole.manager => const PermissionPreset(
      canBill: true,
      canDiscount: true,
      canReturn: true,
      canPurchase: true,
      canAdjustStock: true,
      canViewReports: true,
      canManageUsers: false,
      canManageSettings: true,
    ),
    EmployeeRole.pharmacist => const PermissionPreset(
      canBill: true,
      canDiscount: false,
      canReturn: true,
      canPurchase: true,
      canAdjustStock: true,
      canViewReports: true,
      canManageUsers: false,
      canManageSettings: false,
    ),
    EmployeeRole.cashier => const PermissionPreset(
      canBill: true,
      canDiscount: false,
      canReturn: false,
      canPurchase: false,
      canAdjustStock: false,
      canViewReports: false,
      canManageUsers: false,
      canManageSettings: false,
    ),
  };
}

class PermissionPreset {
  const PermissionPreset({
    required this.canBill,
    required this.canDiscount,
    required this.canReturn,
    required this.canPurchase,
    required this.canAdjustStock,
    required this.canViewReports,
    required this.canManageUsers,
    required this.canManageSettings,
  });

  final bool canBill;
  final bool canDiscount;
  final bool canReturn;
  final bool canPurchase;
  final bool canAdjustStock;
  final bool canViewReports;
  final bool canManageUsers;
  final bool canManageSettings;

  factory PermissionPreset.fromEmployee(Employee e) => PermissionPreset(
    canBill: e.canBill,
    canDiscount: e.canDiscount,
    canReturn: e.canReturn,
    canPurchase: e.canPurchase,
    canAdjustStock: e.canAdjustStock,
    canViewReports: e.canViewReports,
    canManageUsers: e.canManageUsers,
    canManageSettings: e.canManageSettings,
  );
}

enum AppPermission {
  billing('Billing (POS)'),
  discount('Apply / Override Discounts'),
  returns('Sales & Purchase Returns'),
  purchase('Purchases & Supplier Payments'),
  stockAdjust('Stock Adjustments & Counts'),
  viewReports('Reports & Analytics'),
  manageUsers('Team & Permissions'),
  manageSettings('Settings & Backup');

  const AppPermission(this.label);
  final String label;

  bool isGranted(Employee? employee) {
    if (employee == null) return false;
    if (!employee.isActive) return false;
    return switch (this) {
      AppPermission.billing => employee.canBill,
      AppPermission.discount => employee.canDiscount,
      AppPermission.returns => employee.canReturn,
      AppPermission.purchase => employee.canPurchase,
      AppPermission.stockAdjust => employee.canAdjustStock,
      AppPermission.viewReports => employee.canViewReports,
      AppPermission.manageUsers => employee.canManageUsers,
      AppPermission.manageSettings => employee.canManageSettings,
    };
  }
}
