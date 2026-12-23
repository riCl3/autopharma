import 'package:drift/drift.dart';

/// Pharmacy staff accounts with roles (`owner`, `manager`, `pharmacist`,
/// `cashier`) and granular module/action permissions (§11 & §13).
class Employees extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get username => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();

  /// owner | manager | pharmacist | cashier
  TextColumn get role => text().withDefault(const Constant('cashier'))();

  /// Salted SHA-256 hash (`<salt>:<sha256>`) of the employee PIN/password.
  TextColumn get pinHash => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  // Granular action permissions (§11)
  BoolColumn get canBill => boolean().withDefault(const Constant(true))();
  BoolColumn get canDiscount => boolean().withDefault(const Constant(false))();
  BoolColumn get canReturn => boolean().withDefault(const Constant(false))();
  BoolColumn get canPurchase => boolean().withDefault(const Constant(false))();
  BoolColumn get canAdjustStock =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get canViewReports =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get canManageUsers =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get canManageSettings =>
      boolean().withDefault(const Constant(false))();

  // Branch access (§14): null assignedBranchId or allBranchesAccess => all branches
  TextColumn get assignedBranchId => text().nullable()();
  BoolColumn get allBranchesAccess =>
      boolean().withDefault(const Constant(false))();

  DateTimeColumn get lastLoginAt => dateTime().nullable()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
