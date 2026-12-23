import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:autopharma/app/theme/app_theme.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/branches/data/branch_repository.dart';
import 'package:autopharma/features/branches/domain/branch_notifier.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/branches/ui/branches_page.dart';
import 'package:autopharma/features/customers/data/customer_repository.dart';
import 'package:autopharma/features/employees/data/employee_repository.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/reports/data/reports_repository.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';

void main() {
  group('Multi-Branch Operations & Stock Transfers (§14 & §3)', () {
    late AppDatabase db;
    late InventoryRepositoryImpl invRepo;
    late BranchRepositoryImpl branchRepo;
    late PurchaseRepositoryImpl purchaseRepo;
    late SaleRepositoryImpl saleRepo;
    late EmployeeRepositoryImpl empRepo;

    setUp(() {
      db = AppDatabase.custom(NativeDatabase.memory());
      invRepo = InventoryRepositoryImpl(db);
      branchRepo = BranchRepositoryImpl(db, invRepo);
      purchaseRepo = PurchaseRepositoryImpl(db);
      saleRepo = SaleRepositoryImpl(db);
      empRepo = EmployeeRepositoryImpl(db);
    });

    tearDown(() => db.close());

    test(
      'separates stock, purchases and sales by branch and transfers stock atomically',
      () async {
        final owner = await empRepo.seedDefaultOwnerIfEmpty();
        final mainBranch = await branchRepo.seedDefaultBranchIfEmpty();
        expect(mainBranch.id, BranchConstants.mainBranchId);

        final cityBranch = await branchRepo.createBranch(
          name: 'City Center Outlet',
          code: 'city',
          address: '45 MG Road',
          actor: owner,
        );
        expect(cityBranch.code, 'CITY');

        // Duplicate code blocked.
        await expectLater(
          () => branchRepo.createBranch(name: 'Dup', code: 'CITY'),
          throwsA(isA<ValidationException>()),
        );

        await db.into(db.medicines).insert(
          MedicinesCompanion.insert(
            id: 'm1',
            name: 'Amoxicillin 500mg',
            sellPriceCents: 1000,
            stock: 0,
            gstRate: const Value(12),
          ),
        );
        await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(id: 'sup1', name: 'Cipla Dist'),
        );

        // Purchase 20 units into Main Pharmacy ONLY.
        await purchaseRepo.createPurchase(
          CreatePurchaseInput(
            supplierId: 'sup1',
            branchId: mainBranch.id,
            items: [
              PurchaseItemInput(
                medicineId: 'm1',
                batchNumber: 'AMX-1',
                quantity: 20,
                rateCents: 400,
                expiryDate: DateTime.now().add(const Duration(days: 180)),
              ),
            ],
            employeeId: owner.id,
            employeeName: owner.name,
            employeeRole: owner.role,
          ),
        );

        // City Outlet has 0 units before transfer -> selling from City Outlet fails.
        expect(
          (await invRepo.getInventoryItems(branchId: mainBranch.id))
              .single
              .usableUnits,
          20,
        );
        expect(
          (await invRepo.getInventoryItems(branchId: cityBranch.id))
              .single
              .usableUnits,
          0,
        );
        await expectLater(
          () => saleRepo.createSale(
            CheckoutInput(
              branchId: cityBranch.id,
              items: const [SaleCheckoutItem(medicineId: 'm1', quantity: 2)],
              payments: const [
                SalePaymentInput(mode: 'cash', amountCents: 2000),
              ],
            ),
          ),
          throwsA(isA<ValidationException>()),
        );

        // Transfer 8 units from Main -> City Outlet.
        final mainBatch =
            (await invRepo.getBatches(branchId: mainBranch.id)).single;
        final transfer = await branchRepo.transferStock(
          fromBranchId: mainBranch.id,
          toBranchId: cityBranch.id,
          lines: [
            BranchTransferLineInput(sourceBatchId: mainBatch.id, quantity: 8),
          ],
          notes: 'Weekly replenishment',
          actor: owner,
        );
        expect(transfer.fromBranchId, mainBranch.id);
        expect(transfer.toBranchId, cityBranch.id);

        expect(
          (await invRepo.getInventoryItems(branchId: mainBranch.id))
              .single
              .usableUnits,
          12,
        );
        expect(
          (await invRepo.getInventoryItems(branchId: cityBranch.id))
              .single
              .usableUnits,
          8,
        );

        // City Outlet can now sell 3 units; Main Pharmacy sells 2 units.
        final citySale = await saleRepo.createSale(
          CheckoutInput(
            branchId: cityBranch.id,
            items: const [SaleCheckoutItem(medicineId: 'm1', quantity: 3)],
            payments: const [SalePaymentInput(mode: 'upi', amountCents: 3000)],
            cashier: owner.name,
            employeeId: owner.id,
          ),
        );
        final mainSale = await saleRepo.createSale(
          CheckoutInput(
            branchId: mainBranch.id,
            items: const [SaleCheckoutItem(medicineId: 'm1', quantity: 2)],
            payments: const [SalePaymentInput(mode: 'cash', amountCents: 2000)],
            cashier: owner.name,
            employeeId: owner.id,
          ),
        );
        expect(citySale.branchId, cityBranch.id);
        expect(mainSale.branchId, mainBranch.id);

        // Branch-scoped sales query separates bills.
        expect((await saleRepo.getAll(branchId: cityBranch.id)).length, 1);
        expect((await saleRepo.getAll(branchId: mainBranch.id)).length, 1);

        // Remaining stock: Main = 10, City = 5.
        expect(
          (await invRepo.getInventoryItems(branchId: mainBranch.id))
              .single
              .usableUnits,
          10,
        );
        expect(
          (await invRepo.getInventoryItems(branchId: cityBranch.id))
              .single
              .usableUnits,
          5,
        );

        // Branch-wise reports aggregate each outlet accurately.
        final reportsRepo = ReportsRepository(
          saleRepo,
          invRepo,
          CustomerRepositoryImpl(db),
          db: db,
        );
        final allReport = await reportsRepo.getAnalytics();
        expect(allReport.branchSummary.length, 2);
        final citySummary = allReport.branchSummary.firstWhere(
          (r) => r.branchId == cityBranch.id,
        );
        expect(citySummary.billsCount, 1);
        expect(citySummary.revenueCents, 3000);
        expect(citySummary.stockUnits, 5);

        final cityOnlyReport = await reportsRepo.getAnalytics(
          branchId: cityBranch.id,
        );
        expect(cityOnlyReport.branchSummary.length, 1);
        expect(cityOnlyReport.periodGrossSalesCents, 3000);
      },
    );

    test(
      'enforces owner all-branch access and branch-specific employee permissions',
      () async {
        final owner = await empRepo.seedDefaultOwnerIfEmpty();
        final cityBranch = await branchRepo.createBranch(
          name: 'City Outlet',
          code: 'CITY',
          actor: owner,
        );
        final pinnedCashier = await empRepo.createEmployee(
          name: 'Branch Cashier',
          username: 'bcash',
          role: EmployeeRole.cashier,
          pin: '1111',
          assignedBranchId: cityBranch.id,
          allBranchesAccess: false,
          actor: owner,
        );

        expect(BranchConstants.canAccessAllBranches(owner), isTrue);
        expect(BranchConstants.canAccessAllBranches(pinnedCashier), isFalse);
        expect(
          BranchConstants.canAccessBranch(pinnedCashier, cityBranch.id),
          isTrue,
        );
        expect(
          BranchConstants.canAccessBranch(
            pinnedCashier,
            BranchConstants.mainBranchId,
          ),
          isFalse,
        );

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            authNotifierProvider.overrideWith(
              () => _StaticAuthNotifier(
                AuthSessionState(
                  currentUser: pinnedCashier,
                  isLocked: false,
                  requireLogin: false,
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authNotifierProvider.future);
        expect(container.read(activeBranchIdProvider), cityBranch.id);
        expect(
          () => container
              .read(activeBranchIdProvider.notifier)
              .setBranch(BranchConstants.mainBranchId),
          throwsA(isA<ValidationException>()),
        );
      },
    );
  });

  testWidgets('BranchesPage renders outlets and Stock Transfers tab cleanly', (
    tester,
  ) async {
    final db = AppDatabase.custom(NativeDatabase.memory());
    addTearDown(db.close);
    final inv = InventoryRepositoryImpl(db);
    final bRepo = BranchRepositoryImpl(db, inv);
    final mainB = await bRepo.seedDefaultBranchIfEmpty();
    await bRepo.createBranch(name: 'West End Pharmacy', code: 'WEST');
    await db.into(db.medicines).insert(
      MedicinesCompanion.insert(
        id: 'm1',
        name: 'Paracetamol',
        sellPriceCents: 500,
        stock: 0,
      ),
    );
    final batch = await inv.createBatch(
      medicineId: 'm1',
      batchNumber: 'P1',
      quantity: 10,
      branchId: mainB.id,
    );
    final west = (await bRepo.getAll()).firstWhere((b) => b.code == 'WEST');
    await bRepo.transferStock(
      fromBranchId: mainB.id,
      toBranchId: west.id,
      lines: [BranchTransferLineInput(sourceBatchId: batch.id, quantity: 4)],
    );

    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: BranchesPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Branches & Transfers'), findsOneWidget);
    expect(find.text('Main Pharmacy'), findsOneWidget);
    expect(find.text('West End Pharmacy'), findsOneWidget);

    await tester.tap(find.text('Stock Transfers'));
    await tester.pumpAndSettle();
    expect(find.text('Main Pharmacy → West End Pharmacy'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _StaticAuthNotifier extends AuthNotifier {
  _StaticAuthNotifier(this._state);
  final AuthSessionState _state;

  @override
  Future<AuthSessionState> build() async => _state;
}
