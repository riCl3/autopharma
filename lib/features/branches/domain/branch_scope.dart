import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';

/// Shared multi-branch constants & access rules (§14).
abstract final class BranchConstants {
  static const String mainBranchId = 'branch-main';
  static const String mainBranchName = 'Main Pharmacy';
  static const String mainBranchCode = 'MAIN';

  static String resolve(String? branchId) =>
      (branchId == null || branchId.trim().isEmpty)
      ? mainBranchId
      : branchId.trim();

  /// Owners always have access to every branch; other employees can access
  /// all branches when [Employee.allBranchesAccess] is true or no specific
  /// [Employee.assignedBranchId] is pinned.
  static bool canAccessAllBranches(Employee? employee) {
    if (employee == null) return true;
    if (employee.role == EmployeeRole.owner.dbValue) return true;
    if (employee.allBranchesAccess) return true;
    return employee.assignedBranchId == null ||
        employee.assignedBranchId!.trim().isEmpty;
  }

  static bool canAccessBranch(Employee? employee, String branchId) {
    if (canAccessAllBranches(employee)) return true;
    return resolve(employee?.assignedBranchId) == resolve(branchId);
  }

  static List<Branch> accessibleBranches(
    Employee? employee,
    List<Branch> allActive,
  ) {
    if (canAccessAllBranches(employee)) return allActive;
    final assigned = resolve(employee?.assignedBranchId);
    return allActive.where((b) => b.id == assigned).toList();
  }
}
