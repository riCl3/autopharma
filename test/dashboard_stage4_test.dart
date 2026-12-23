import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:autopharma/app/theme/app_theme.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/features/customers/data/customer_repository.dart';
import 'package:autopharma/features/dashboard/data/dashboard_repository.dart';
import 'package:autopharma/features/dashboard/domain/dashboard_notifier.dart';
import 'package:autopharma/features/dashboard/ui/dashboard_page.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/data/medicine_repository.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';

class _FakeDashboardNotifier extends DashboardNotifier {
  _FakeDashboardNotifier(this._view);
  final DashboardViewState _view;

  @override
  Future<DashboardViewState> build() async => _view;
}

void main() {
  group('DashboardRepository Stage 4 stats', () {
    late AppDatabase db;
    late DashboardRepository repo;

    setUp(() {
      db = AppDatabase.custom(NativeDatabase.memory());
      repo = DashboardRepository(
        MedicineRepositoryImpl(db),
        SaleRepositoryImpl(db),
        InventoryRepositoryImpl(db),
        purchaseRepo: PurchaseRepositoryImpl(db),
        customerRepo: CustomerRepositoryImpl(db),
        db: db,
      );
    });

    tearDown(() => db.close());

    test(
      'computes today purchases, gross profit, collection modes and alerts',
      () async {
        final now = DateTime.now();

        // 1. Medicines: one healthy, one low-stock.
        await db.into(db.medicines).insert(
          MedicinesCompanion.insert(
            id: 'm-ok',
            name: 'Paracetamol 500mg',
            sellPriceCents: 1000,
            stock: 50,
            minStockLevel: const Value(10),
            gstRate: const Value(12),
          ),
        );
        await db.into(db.medicines).insert(
          MedicinesCompanion.insert(
            id: 'm-low',
            name: 'Amoxicillin 250mg',
            sellPriceCents: 1200,
            stock: 2,
            minStockLevel: const Value(15),
            gstRate: const Value(12),
          ),
        );

        // 2. Batches: healthy with purchasePriceCents, near expiry (<=30d), expired.
        await db.into(db.inventoryBatch).insert(
          InventoryBatchCompanion.insert(
            id: 'b-ok',
            medicineId: 'm-ok',
            batchNumber: 'B100',
            quantity: 40,
            purchasePriceCents: const Value(500),
            expiryDate: Value(now.add(const Duration(days: 120))),
          ),
        );
        await db.into(db.inventoryBatch).insert(
          InventoryBatchCompanion.insert(
            id: 'b-near',
            medicineId: 'm-low',
            batchNumber: 'B200',
            quantity: 2,
            purchasePriceCents: const Value(600),
            expiryDate: Value(now.add(const Duration(days: 12))),
          ),
        );
        await db.into(db.inventoryBatch).insert(
          InventoryBatchCompanion.insert(
            id: 'b-exp',
            medicineId: 'm-ok',
            batchNumber: 'B300',
            quantity: 5,
            purchasePriceCents: const Value(400),
            expiryDate: Value(now.subtract(const Duration(days: 4))),
          ),
        );

        // 3. Customer with opening balance + today's credit sale.
        await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'c1',
            name: 'Ravi Kumar',
            openingBalanceCents: const Value(200),
          ),
        );

        // Completed sale today: total 2400 (taxable 2200, tax 200), paid 1800 (1000 Cash + 800 UPI), due 600.
        await db.into(db.sales).insert(
          SalesCompanion.insert(
            id: 's1',
            invoiceNo: const Value('INV-001'),
            customerId: const Value('c1'),
            totalCents: 2400,
            subtotalCents: const Value(2200),
            taxableCents: const Value(2200),
            taxCents: const Value(200),
            paidCents: const Value(1800),
            dueCents: const Value(600),
            status: const Value('completed'),
            saleDate: Value(now),
          ),
        );
        // SaleItem: 2 units from b-ok (purchase cost 500 each -> COGS = 1000).
        // Profit = taxable 2200 - COGS 1000 = 1200.
        await db.into(db.saleItems).insert(
          SaleItemsCompanion.insert(
            saleId: 's1',
            medicineId: 'm-ok',
            batchId: const Value('b-ok'),
            quantity: 2,
            unitPriceCents: 1100,
            subtotalCents: 2200,
            taxableCents: const Value(2200),
            taxCents: const Value(200),
            lineTotalCents: const Value(2400),
            gstRate: const Value(12),
          ),
        );
        await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            id: 'p1',
            saleId: 's1',
            mode: const Value('cash'),
            amountCents: 1000,
            date: Value(now),
          ),
        );
        await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            id: 'p2',
            saleId: 's1',
            mode: const Value('upi'),
            amountCents: 800,
            date: Value(now),
          ),
        );

        // Voided sale today must be excluded.
        await db.into(db.sales).insert(
          SalesCompanion.insert(
            id: 's-void',
            totalCents: 9999,
            paidCents: const Value(9999),
            status: const Value('void'),
            saleDate: Value(now),
          ),
        );

        // 4. Supplier + today's purchase + partial payment -> supplier payable.
        await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(id: 'sup1', name: 'Cipla Distributors'),
        );
        await db.into(db.purchases).insert(
          PurchasesCompanion.insert(
            id: 'pur1',
            docNumber: 'PUR-001',
            supplierId: 'sup1',
            invoiceDate: Value(now),
            subtotalCents: const Value(3500),
            taxCents: const Value(500),
            totalCents: const Value(4000),
            paidCents: const Value(1500),
          ),
        );
        await db.into(db.supplierPayments).insert(
          SupplierPaymentsCompanion.insert(
            id: 'sp1',
            supplierId: 'sup1',
            amountCents: 1500,
            date: Value(now),
          ),
        );

        final stats = await repo.getStats();

        expect(stats.todaySalesCount, 1);
        expect(stats.todayRevenueCents, 2400);
        expect(stats.todayPurchasesCount, 1);
        expect(stats.todayPurchasesCents, 4000);
        expect(stats.todayGrossProfitCents, 1200);

        expect(stats.todayCollection.cashCents, 1000);
        expect(stats.todayCollection.upiCents, 800);
        expect(stats.todayCollection.cardCents, 0);
        expect(stats.todayCollection.creditCents, 600);

        expect(stats.lowStockCount, 1);
        expect(stats.nearExpiryCount, 1);
        expect(stats.expiredBatchCount, 1);
        expect(stats.pendingCustomerDuesCount, 1);
        expect(stats.pendingCustomerDuesCents, 800); // 200 opening + 600 due
        expect(stats.pendingSupplierPaymentsCount, 1);
        expect(stats.pendingSupplierPaymentsCents, 2500); // 4000 - 1500
      },
    );
  });

  testWidgets('DashboardPage renders Today collection and Important alerts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final view = DashboardViewState(
      daily: [DailySale(date: now, cents: 5400)],
      stats: DashboardStats(
        totalMedicines: 25,
        lowStockCount: 2,
        lowStockMedicines: const [],
        totalSalesCount: 10,
        todaySalesCount: 4,
        totalRevenueCents: 20000,
        todayRevenueCents: 5400,
        todayPurchasesCents: 3200,
        todayPurchasesCount: 2,
        todayGrossProfitCents: 1850,
        todayCollection: const PaymentCollectionSummary(
          cashCents: 2000,
          upiCents: 1800,
          cardCents: 1000,
          creditCents: 600,
        ),
        nearExpiryCount: 3,
        expiredBatchCount: 1,
        pendingCustomerDuesCount: 2,
        pendingCustomerDuesCents: 1500,
        pendingSupplierPaymentsCount: 1,
        pendingSupplierPaymentsCents: 4500,
        recentSales: const [],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dashboardNotifierProvider.overrideWith(
            () => _FakeDashboardNotifier(view),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: DashboardPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('TODAY’S PURCHASES'), findsOneWidget);
    expect(find.text('EST. GROSS PROFIT'), findsOneWidget);
    expect(find.text(CurrencyUtils.format(3200)), findsOneWidget);
    expect(find.text(CurrencyUtils.format(1850)), findsOneWidget);

    expect(find.text('TODAY’S COLLECTION'), findsOneWidget);
    expect(find.text('Cash: '), findsOneWidget);
    expect(find.text('UPI: '), findsOneWidget);
    expect(find.text('Card: '), findsOneWidget);
    expect(find.text('Credit / Due: '), findsOneWidget);

    expect(find.text('IMPORTANT ALERTS'), findsOneWidget);
    expect(find.text('2 low-stock medicine(s)'), findsOneWidget);
    expect(find.text('3 batch(es) expiring ≤ 30d'), findsOneWidget);
    expect(find.text('1 expired batch(es)'), findsOneWidget);
    expect(
      find.text('2 customer due(s) · ${CurrencyUtils.format(1500)}'),
      findsOneWidget,
    );
    expect(
      find.text('1 supplier payable(s) · ${CurrencyUtils.format(4500)}'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
