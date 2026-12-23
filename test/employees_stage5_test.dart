import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:autopharma/app/theme/app_theme.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/security/pin_hasher.dart';
import 'package:autopharma/features/employees/data/employee_repository.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/employees/ui/employees_page.dart';
import 'package:autopharma/features/employees/ui/login_screen.dart';
import 'package:autopharma/features/employees/ui/permission_guard.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';

void main() {
  test('PinHasher creates salted hashes and verifies correctly', () {
    final h1 = PinHasher.hash('5678');
    final h2 = PinHasher.hash('5678');
    expect(h1, isNot(h2)); // Unique random salts
    expect(PinHasher.verify('5678', h1), isTrue);
    expect(PinHasher.verify('0000', h1), isFalse);
    expect(PinHasher.verify('5678', 'bad-format'), isFalse);
  });

  group('EmployeeRepository, RBAC & Accountability', () {
    late AppDatabase db;
    late EmployeeRepositoryImpl empRepo;

    setUp(() {
      db = AppDatabase.custom(NativeDatabase.memory());
      empRepo = EmployeeRepositoryImpl(db);
    });

    tearDown(() => db.close());

    test('seeds default owner, manages employees, roles, deactivation & auth', () async {
      final owner = await empRepo.seedDefaultOwnerIfEmpty();
      expect(owner.username, 'owner');
      expect(EmployeeRole.fromDb(owner.role), EmployeeRole.owner);
      expect(AppPermission.manageUsers.isGranted(owner), isTrue);

      // Create cashier and pharmacist.
      final cashier = await empRepo.createEmployee(
        name: 'Anita Verma',
        username: 'Anita',
        role: EmployeeRole.cashier,
        pin: '2222',
        actor: owner,
      );
      expect(cashier.username, 'anita');
      expect(AppPermission.billing.isGranted(cashier), isTrue);
      expect(AppPermission.discount.isGranted(cashier), isFalse);
      expect(AppPermission.purchase.isGranted(cashier), isFalse);

      final manager = await empRepo.createEmployee(
        name: 'Rajesh Nair',
        username: 'rajesh',
        role: EmployeeRole.manager,
        pin: '9999',
        actor: owner,
      );
      expect(AppPermission.discount.isGranted(manager), isTrue);
      expect(AppPermission.viewReports.isGranted(manager), isTrue);

      // Duplicate username blocked.
      await expectLater(
        () => empRepo.createEmployee(
          name: 'Dup',
          username: 'ANITA',
          role: EmployeeRole.cashier,
          pin: '1111',
        ),
        throwsA(isA<ValidationException>()),
      );

      // Cannot deactivate the last active owner.
      await expectLater(
        () => empRepo.setActive(owner.id, false, actor: owner),
        throwsA(isA<ValidationException>()),
      );

      // Manager override verifies manager PIN, rejects cashier PIN.
      final matchedMgr = await empRepo.verifyManagerOverride('9999');
      expect(matchedMgr?.id, manager.id);
      expect(await empRepo.verifyManagerOverride('2222'), isNull);

      // Authenticate cashier, then deactivate and confirm login is rejected.
      final loggedIn = await empRepo.authenticate('anita', '2222');
      expect(loggedIn.lastLoginAt, isNotNull);

      await empRepo.setActive(cashier.id, false, actor: owner);
      await expectLater(
        () => empRepo.authenticate('anita', '2222'),
        throwsA(isA<ValidationException>()),
      );

      final logs = await empRepo.getActivityLogs();
      expect(logs.any((l) => l.action == 'employee.created'), isTrue);
      expect(logs.any((l) => l.action == 'auth.login'), isTrue);
      expect(logs.any((l) => l.action == 'employee.deactivated'), isTrue);
    });

    test(
      'records employee accountability on sales, returns, cancellations, purchases & stock adjustments',
      () async {
        final owner = await empRepo.seedDefaultOwnerIfEmpty();
        final cashier = await empRepo.createEmployee(
          name: 'Kiran Patel',
          username: 'kiran',
          role: EmployeeRole.cashier,
          pin: '4321',
          actor: owner,
        );

        await db.into(db.medicines).insert(
          MedicinesCompanion.insert(
            id: 'm1',
            name: 'Paracetamol 500mg',
            sellPriceCents: 1000,
            stock: 0,
            gstRate: const Value(12),
          ),
        );
        await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(id: 'sup1', name: 'Cipla Dist'),
        );

        final purchaseRepo = PurchaseRepositoryImpl(db);
        final pur = await purchaseRepo.createPurchase(
          CreatePurchaseInput(
            supplierId: 'sup1',
            items: [
              PurchaseItemInput(
                medicineId: 'm1',
                batchNumber: 'B1',
                quantity: 20,
                rateCents: 500,
                expiryDate: DateTime.now().add(const Duration(days: 180)),
              ),
            ],
            paidCents: 1000,
            employeeId: owner.id,
            employeeName: owner.name,
            employeeRole: owner.role,
          ),
        );
        expect(pur.id, isNotEmpty);

        final saleRepo = SaleRepositoryImpl(db);
        final sale = await saleRepo.createSale(
          CheckoutInput(
            items: const [SaleCheckoutItem(medicineId: 'm1', quantity: 2)],
            payments: const [SalePaymentInput(mode: 'cash', amountCents: 2000)],
            cashier: cashier.name,
            employeeId: cashier.id,
            employeeRole: cashier.role,
          ),
        );
        expect(sale.employeeId, cashier.id);
        expect(sale.cashier, 'Kiran Patel');

        await saleRepo.cancelSale(
          sale.id,
          reason: 'Customer changed mind',
          employeeId: owner.id,
          employeeName: owner.name,
          employeeRole: owner.role,
        );
        final cancelled = await saleRepo.getById(sale.id);
        expect(cancelled?.modifiedByEmployeeId, owner.id);
        expect(cancelled?.modifiedByName, owner.name);

        final invRepo = InventoryRepositoryImpl(db);
        final batches = await invRepo.getBatches();
        await invRepo.adjustStock(
          batchId: batches.first.id,
          reason: StockAdjustmentReason.damaged,
          input: 1,
          employeeId: owner.id,
          employeeName: owner.name,
          employeeRole: owner.role,
        );

        final logs = await empRepo.getActivityLogs();
        final actions = logs.map((l) => l.action).toSet();
        expect(actions, containsAll([
          'purchase.created',
          'sale.created',
          'sale.cancelled',
          'stock.adjusted',
        ]));
      },
    );
  });

  group('Stage 5 UI: Login, PermissionGuard & EmployeesPage', () {
    testWidgets('PermissionGuard blocks restricted role and shows Switch employee', (
      tester,
    ) async {
      final now = DateTime.now();
      final cashier = Employee(
        id: 'emp-c1',
        name: 'Anita',
        username: 'anita',
        role: 'cashier',
        pinHash: PinHasher.hash('1234'),
        isActive: true,
        canBill: true,
        canDiscount: false,
        canReturn: false,
        canPurchase: false,
        canAdjustStock: false,
        canViewReports: false,
        canManageUsers: false,
        canManageSettings: false,
        allBranchesAccess: false,
        createdAt: now,
        updatedAt: now,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authNotifierProvider.overrideWith(
              () => _StaticAuthNotifier(
                AuthSessionState(
                  currentUser: cashier,
                  isLocked: false,
                  requireLogin: false,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: PermissionGuard(
                permission: AppPermission.manageUsers,
                featureName: 'Team & Access Management',
                child: Text('Protected Content'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Access Restricted'), findsOneWidget);
      expect(find.text('Protected Content'), findsNothing);
      expect(find.text('Switch employee'), findsOneWidget);
    });

    testWidgets('EmployeesPage renders team members and Activity Log tab', (
      tester,
    ) async {
      final db = AppDatabase.custom(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = EmployeeRepositoryImpl(db);
      final owner = await repo.seedDefaultOwnerIfEmpty();
      await repo.createEmployee(
        name: 'Meera Shah',
        username: 'meera',
        role: EmployeeRole.pharmacist,
        pin: '5555',
        actor: owner,
      );

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            authNotifierProvider.overrideWith(
              () => _StaticAuthNotifier(
                AuthSessionState(
                  currentUser: owner,
                  isLocked: false,
                  requireLogin: false,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: EmployeesPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Team & Access'), findsOneWidget);
      expect(find.text('Store Owner'), findsOneWidget);
      expect(find.text('Meera Shah'), findsOneWidget);

      await tester.tap(find.text('Activity Log'));
      await tester.pumpAndSettle();
      expect(find.text('employee.created'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('LoginScreen signs in user and shows error for invalid PIN', (
      tester,
    ) async {
      final db = AppDatabase.custom(NativeDatabase.memory());
      addTearDown(db.close);
      await EmployeeRepositoryImpl(db).seedDefaultOwnerIfEmpty();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Username'), 'owner');
      await tester.enterText(
        find.widgetWithText(TextField, 'PIN / Password'),
        '0000',
      );
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      expect(find.text('Invalid username or PIN'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'PIN / Password'),
        '1234',
      );
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      expect(find.text('Invalid username or PIN'), findsNothing);
    });
  });
}

class _StaticAuthNotifier extends AuthNotifier {
  _StaticAuthNotifier(this._state);
  final AuthSessionState _state;

  @override
  Future<AuthSessionState> build() async => _state;
}
