import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/app/theme/app_theme.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/inventory/data/demo_sales_seed.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/reports/data/reports_repository.dart';
import 'package:autopharma/features/reports/domain/reports_notifier.dart';
import 'package:autopharma/features/reports/ui/reports_page.dart';

/// Fixed "now" so window/weekday assertions are deterministic.
final _now = DateTime(2026, 12, 10, 15);

Medicine _medicine(
  String id,
  String name, {
  required int sellPriceCents,
  required int threshold,
}) => Medicine(
  id: id,
  name: name,
  sku: id.toUpperCase(),
  sellPriceCents: sellPriceCents,
  stock: 0,
  minStockLevel: threshold,
  gstRate: 12,
  prescriptionRequired: false,
  isActive: true,
  createdAt: _now,
  updatedAt: _now,
);

InventoryBatchData _batch(
  String id,
  String medicineId,
  int quantity,
  DateTime? expiry,
) => InventoryBatchData(
  id: id,
  medicineId: medicineId,
  batchNumber: id.toUpperCase(),
  quantity: quantity,
  expiryDate: expiry,
  createdAt: _now,
  updatedAt: _now,
);

ReportsData _sampleData() {
  final paracetamol = _medicine(
    'med-par',
    'Paracetamol',
    sellPriceCents: 500,
    threshold: 20,
  );
  final amoxicillin = _medicine(
    'med-amx',
    'Amoxicillin',
    sellPriceCents: 850,
    threshold: 15,
  );
  final insulin = _medicine(
    'med-ins',
    'Insulin',
    sellPriceCents: 1500,
    threshold: 5,
  );

  final inventoryItems = [
    InventoryItem(
      medicine: paracetamol,
      batches: [
        _batch('b1', 'med-par', 120, _now.add(const Duration(days: 210))),
        _batch('b2', 'med-par', 5, _now.subtract(const Duration(days: 3))),
      ],
    ),
    InventoryItem(
      medicine: amoxicillin,
      batches: [
        _batch('b3', 'med-amx', 40, _now.add(const Duration(days: 80))),
      ],
    ),
    InventoryItem(
      medicine: insulin,
      batches: [_batch('b4', 'med-ins', 0, _now.add(const Duration(days: 90)))],
    ),
  ];

  final sales = [
    // Today, morning, named customer: 2x Paracetamol + 1x Amoxicillin.
    Sale(
      id: 's1',
      customerId: 'c1',
      totalCents: 1500,
      subtotalCents: 1500,
      discountCents: 0,
      taxableCents: 0,
      taxCents: 0,
      roundOffCents: 0,
      paidCents: 0,
      dueCents: 0,
      status: 'completed',
      saleDate: DateTime(2026, 12, 10, 10),
      createdAt: _now,
    ),
    // Yesterday evening, walk-in: 1x Paracetamol.
    Sale(
      id: 's2',
      totalCents: 900,
      subtotalCents: 900,
      discountCents: 0,
      taxableCents: 0,
      taxCents: 0,
      roundOffCents: 0,
      paidCents: 0,
      dueCents: 0,
      status: 'completed',
      saleDate: DateTime(2026, 12, 9, 19),
      createdAt: _now,
    ),
    // Outside the 180-day window: must be ignored everywhere.
    Sale(
      id: 's3',
      totalCents: 99999,
      subtotalCents: 99999,
      discountCents: 0,
      taxableCents: 0,
      taxCents: 0,
      roundOffCents: 0,
      paidCents: 0,
      dueCents: 0,
      status: 'completed',
      saleDate: _now.subtract(const Duration(days: 200)),
      createdAt: _now,
    ),
  ];

  const items = [
    SaleItem(
      id: 1,
      saleId: 's1',
      medicineId: 'med-par',
      quantity: 2,
      unitPriceCents: 500,
      subtotalCents: 1000,
      discountCents: 0,
      discountPercent: 0,
      taxableCents: 1000,
      taxCents: 0,
      lineTotalCents: 1000,
    ),
    SaleItem(
      id: 2,
      saleId: 's1',
      medicineId: 'med-amx',
      quantity: 1,
      unitPriceCents: 500,
      subtotalCents: 500,
      discountCents: 0,
      discountPercent: 0,
      taxableCents: 500,
      taxCents: 0,
      lineTotalCents: 500,
    ),
    SaleItem(
      id: 3,
      saleId: 's2',
      medicineId: 'med-par',
      quantity: 1,
      unitPriceCents: 900,
      subtotalCents: 900,
      discountCents: 0,
      discountPercent: 0,
      taxableCents: 900,
      taxCents: 0,
      lineTotalCents: 900,
    ),
  ];

  return buildReportsData(
    sales: sales,
    saleItems: items,
    inventoryItems: inventoryItems,
    customers: [
      Customer(
        id: 'c1',
        name: 'Asha Rao',
        openingBalanceCents: 0,
        createdAt: _now,
      ),
    ],
    adjustments: [
      StockAdjustment(
        id: 'a1',
        batchId: 'b1',
        quantity: -5,
        reason: StockAdjustmentReason.damaged.dbValue,
        createdAt: _now,
      ),
    ],
    now: _now,
  );
}

class _FakeReportsNotifier extends ReportsNotifier {
  _FakeReportsNotifier(this._data);

  final ReportsData _data;

  @override
  Future<ReportsData> build() async => _data;
}

Future<void> _pumpReports(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reportsNotifierProvider.overrideWith(
          () => _FakeReportsNotifier(_sampleData()),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: ReportsPage()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('demo sales seed', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase.custom(NativeDatabase.memory());
      await seedInventoryIfEmpty(db);
    });

    tearDown(() => db.close());

    test('seeds a plausible 180-day dataset exactly once', () async {
      await seedDemoSalesIfEmpty(db);
      final salesAfterFirst = await db.select(db.sales).get();
      expect(salesAfterFirst.length, greaterThan(300));
      expect(
        salesAfterFirst.every((s) => !s.saleDate.isAfter(DateTime.now())),
        isTrue,
      );

      // Idempotent: a second call must not duplicate anything.
      await seedDemoSalesIfEmpty(db);
      expect((await db.select(db.sales).get()).length, salesAfterFirst.length);
      expect((await db.select(db.customers).get()).length, 12);

      // Every sale total equals the sum of its line items.
      final items = await db.select(db.saleItems).get();
      final totals = <String, int>{};
      for (final item in items) {
        totals[item.saleId] = (totals[item.saleId] ?? 0) + item.subtotalCents;
      }
      for (final sale in salesAfterFirst) {
        expect(totals[sale.id], sale.totalCents);
      }

      // And the seeded data feeds the analytics aggregation.
      final data = buildReportsData(
        sales: salesAfterFirst,
        saleItems: items,
        inventoryItems: await InventoryRepositoryImpl(db).getInventoryItems(),
        customers: await db.select(db.customers).get(),
        adjustments: const [],
      );
      expect(data.hasSales, isTrue);
      expect(data.topMedicines, isNotEmpty);
      expect(data.daily.where((d) => d.orders > 0).length, greaterThan(150));
    });
  });

  group('buildReportsData', () {
    final data = _sampleData();

    test('daily series is zero-filled for the full window', () {
      expect(data.daily.length, reportsWindowDays);
      final today = data.daily.last;
      expect(today.orders, 1);
      expect(today.cents, 1500);
      expect(today.units, 3);
      final yesterday = data.daily[data.daily.length - 2];
      expect(yesterday.orders, 1);
      expect(yesterday.units, 1);
      // The 200-days-ago sale must not leak into any aggregate.
      expect(data.daily.fold<int>(0, (sum, p) => sum + p.cents), 2400);
    });

    test('weekday and time-of-day buckets sum to window revenue/orders', () {
      expect(data.weekdayCents.fold<int>(0, (sum, v) => sum + v), 2400);
      expect(
        [for (final b in data.timeOfDay) b.count],
        [1, 0, 1, 0], // Morning, Afternoon, Evening, Night
      );
    });

    test('bestsellers aggregate sale items per medicine', () {
      expect(data.topMedicines.first.name, 'Paracetamol');
      expect(data.topMedicines.first.revenueCents, 1900);
      expect(data.topMedicines.first.units, 3);
      expect(data.topMedicines.last.name, 'Amoxicillin');
    });

    test('customer mix separates named vs walk-in revenue', () {
      expect(data.totalCustomers, 1);
      expect(data.oneTimeCustomers, 1);
      expect(data.repeatCustomers, 0);
      expect(data.knownCustomerRevenueCents, 1500);
      expect(data.walkInRevenueCents, 900);
      expect(data.topCustomers.single.name, 'Asha Rao');
    });

    test('inventory health counts stock status, expiry and value', () {
      expect(data.inStockCount, 2);
      expect(data.lowStockCount, 0);
      expect(data.outOfStockCount, 1);
      expect(data.usableUnits, 160);
      expect(data.expiredUnits, 5);
      // 120 x 500c + 40 x 850c.
      expect(data.stockValueCents, 94000);
      expect(data.expiryBuckets.first.label, 'Expired');
      expect(data.expiryBuckets.first.count, 1);
      expect(data.adjustmentsByReason.single.label, 'Damaged');
    });
  });

  testWidgets('desktop analytics renders every panel', (tester) async {
    await _pumpReports(tester, const Size(1400, 1000));

    expect(find.text('Analytics'), findsOneWidget);
    expect(find.text('Revenue trend'), findsOneWidget);
    expect(find.text('Orders per day'), findsOneWidget);
    expect(find.text('Average order value'), findsOneWidget);
    expect(find.text('Revenue by weekday'), findsOneWidget);

    // The range selector is functional.
    await tester.tap(find.text('90D'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Remaining panels are below the fold in a lazy ListView.
    await tester.scrollUntilVisible(find.text('Bestselling medicines'), 400);
    expect(find.text('Bestselling medicines'), findsOneWidget);
    expect(find.text('Paracetamol'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Customers'), 400);
    expect(find.text('Customers'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Stock health'), 400);
    expect(find.text('Stock health'), findsOneWidget);
    expect(find.text('Expiry timeline'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Stock adjustments'), 400);
    expect(find.text('Stock adjustments'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile analytics stacks without overflowing', (tester) async {
    await _pumpReports(tester, const Size(390, 844));

    expect(find.text('Analytics'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Stock health'), 400);
    expect(find.text('Stock health'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('Stage 4 financial, GST & stock reports', () {
    test(
      'buildReportsData computes sales periods, GST slabs, profit, dues, purchases & stock reports',
      () {
        final paracetamol = _medicine(
          'med-par',
          'Paracetamol',
          sellPriceCents: 1000,
          threshold: 25,
        );
        final amoxicillin = _medicine(
          'med-amx',
          'Amoxicillin',
          sellPriceCents: 2000,
          threshold: 5,
        );

        final inventoryItems = [
          InventoryItem(
            medicine: paracetamol,
            batches: [
              InventoryBatchData(
                id: 'b-ok',
                medicineId: 'med-par',
                batchNumber: 'P1',
                quantity: 10, // Below threshold 25 -> low stock
                purchasePriceCents: 400,
                sellingPriceCents: 1200,
                expiryDate: _now.add(const Duration(days: 20)),
                createdAt: _now,
                updatedAt: _now,
              ),
              InventoryBatchData(
                id: 'b-exp',
                medicineId: 'med-par',
                batchNumber: 'P-EXP',
                quantity: 3,
                purchasePriceCents: 300,
                expiryDate: _now.subtract(const Duration(days: 5)),
                createdAt: _now,
                updatedAt: _now,
              ),
            ],
          ),
          InventoryItem(
            medicine: amoxicillin,
            batches: [
              InventoryBatchData(
                id: 'b-amx',
                medicineId: 'med-amx',
                batchNumber: 'A1',
                quantity: 30,
                purchasePriceCents: 900,
                expiryDate: _now.add(const Duration(days: 150)),
                createdAt: _now,
                updatedAt: _now,
              ),
            ],
          ),
        ];

        final sales = [
          Sale(
            id: 's-today',
            invoiceNo: 'INV-101',
            customerId: 'c1',
            totalCents: 2680,
            subtotalCents: 2400,
            discountCents: 0,
            taxableCents: 2400,
            taxCents: 280,
            roundOffCents: 0,
            paidCents: 2000,
            dueCents: 680,
            status: 'completed',
            saleDate: _now,
            createdAt: _now,
          ),
          // Older sale outside a 5-day filter window
          Sale(
            id: 's-old',
            invoiceNo: 'INV-050',
            totalCents: 1000,
            subtotalCents: 1000,
            discountCents: 0,
            taxableCents: 1000,
            taxCents: 0,
            roundOffCents: 0,
            paidCents: 1000,
            dueCents: 0,
            status: 'completed',
            saleDate: _now.subtract(const Duration(days: 20)),
            createdAt: _now,
          ),
        ];

        final saleItems = [
          const SaleItem(
            id: 1,
            saleId: 's-today',
            medicineId: 'med-par',
            batchId: 'b-ok',
            quantity: 2,
            unitPriceCents: 500,
            subtotalCents: 1000,
            discountCents: 0,
            discountPercent: 0,
            taxableCents: 1000,
            taxCents: 120,
            lineTotalCents: 1120,
            gstRate: 12,
          ),
          const SaleItem(
            id: 2,
            saleId: 's-today',
            medicineId: 'med-amx',
            batchId: 'b-amx',
            quantity: 1,
            unitPriceCents: 1400,
            subtotalCents: 1400,
            discountCents: 0,
            discountPercent: 0,
            taxableCents: 1400,
            taxCents: 160,
            lineTotalCents: 1560,
            gstRate: 18,
          ),
          const SaleItem(
            id: 3,
            saleId: 's-old',
            medicineId: 'med-par',
            batchId: 'b-ok',
            quantity: 1,
            unitPriceCents: 1000,
            subtotalCents: 1000,
            discountCents: 0,
            discountPercent: 0,
            taxableCents: 1000,
            taxCents: 0,
            lineTotalCents: 1000,
            gstRate: 0,
          ),
        ];

        final purchases = [
          Purchase(
            id: 'pur1',
            docNumber: 'PUR-01',
            supplierId: 'sup1',
            invoiceNo: 'SP-88',
            invoiceDate: _now,
            subtotalCents: 5000,
            discountCents: 0,
            taxCents: 600,
            roundOffCents: 0,
            totalCents: 5600,
            paidCents: 2000,
            createdAt: _now,
            updatedAt: _now,
          ),
        ];

        final report = buildReportsData(
          sales: sales,
          saleItems: saleItems,
          inventoryItems: inventoryItems,
          customers: [
            Customer(
              id: 'c1',
              name: 'Asha Rao',
              phone: '9876543210',
              openingBalanceCents: 120,
              createdAt: _now,
            ),
          ],
          adjustments: [
            StockAdjustment(
              id: 'adj1',
              batchId: 'b-ok',
              quantity: -2,
              reason: StockAdjustmentReason.damaged.dbValue,
              note: 'Broken blister',
              createdAt: _now,
            ),
          ],
          purchases: purchases,
          suppliers: [
            Supplier(
              id: 'sup1',
              name: 'Sun Pharma Dist',
              phone: '9000011111',
              gstin: '27AAAAA0000A1Z5',
              paymentTermsDays: 30,
              openingBalanceCents: 0,
              isActive: true,
              createdAt: _now,
              updatedAt: _now,
            ),
          ],
          supplierPayments: [
            SupplierPayment(
              id: 'sp1',
              supplierId: 'sup1',
              amountCents: 2000,
              mode: 'upi',
              date: _now,
              createdAt: _now,
            ),
          ],
          payments: [
            Payment(
              id: 'p1',
              saleId: 's-today',
              mode: 'cash',
              amountCents: 1200,
              date: _now,
              createdAt: _now,
            ),
            Payment(
              id: 'p2',
              saleId: 's-today',
              mode: 'upi',
              amountCents: 800,
              date: _now,
              createdAt: _now,
            ),
          ],
          from: _now.subtract(const Duration(days: 5)),
          to: _now,
          now: _now,
        );

        // Date filter excludes s-old
        expect(report.dailySalesReport.length, 1);
        expect(report.monthlySalesReport.single.label, '2026-12');
        expect(report.yearlySalesReport.single.label, '2026');
        // COGS = 2 * 400 (b-ok) + 1 * 900 (b-amx) = 1700; taxable = 2400 -> profit = 700
        expect(report.periodCogsCents, 1700);
        expect(report.periodGrossProfitCents, 700);

        // GST slabs sorted 12% and 18%
        expect(report.gstSummary.length, 2);
        expect(report.gstSummary[0].gstRate, 12);
        expect(report.gstSummary[0].cgstCents, 60);
        expect(report.gstSummary[0].sgstCents, 60);
        expect(report.gstSummary[1].gstRate, 18);

        // Payments: Cash 1200, UPI 800, Credit 680
        expect(
          report.paymentSummary.firstWhere((p) => p.mode == 'cash').amountCents,
          1200,
        );
        expect(
          report.paymentSummary.firstWhere((p) => p.mode == 'upi').amountCents,
          800,
        );
        expect(
          report.paymentSummary
              .firstWhere((p) => p.mode == 'credit')
              .amountCents,
          680,
        );

        // Purchases & supplier outstanding
        expect(report.purchaseReport.single.docNumber, 'PUR-01');
        expect(report.supplierOutstandings.single.outstandingCents, 3600);

        // Customer dues: 120 opening + 680 due = 800
        expect(report.customerDues.single.outstandingCents, 800);

        // Stock reports
        expect(report.currentStockReport.length, 2);
        expect(report.lowStockReport.single.medicineName, 'Paracetamol');
        expect(report.lowStockReport.single.shortfall, 15);
        expect(report.expiryReport.single.batchNumber, 'P1');
        expect(report.expiredStockReport.single.batchNumber, 'P-EXP');
        expect(report.adjustmentHistoryReport.single.note, 'Broken blister');
        expect(report.medicineSalesReport.length, 2);
      },
    );

    testWidgets(
      'ReportsPage switches between Sales & Finance and Stock Reports tabs without overflow',
      (tester) async {
        await _pumpReports(tester, const Size(1400, 1000));

        await tester.tap(find.text('Sales & Finance'));
        await tester.pumpAndSettle();
        expect(find.text('Daily Sales Report'), findsOneWidget);
        expect(find.text('Export CSV'), findsOneWidget);
        expect(find.text('Save PDF'), findsOneWidget);
        expect(find.text('Print'), findsOneWidget);

        await tester.tap(find.text('GST Summary'));
        await tester.pumpAndSettle();
        expect(find.text('GST Sales Summary'), findsOneWidget);

        await tester.tap(find.text('Gross Profit'));
        await tester.pumpAndSettle();
        expect(find.text('Gross Profit Report'), findsOneWidget);
        expect(find.text('PURCHASE COGS'), findsOneWidget);

        await tester.tap(find.text('Stock Reports'));
        await tester.pumpAndSettle();
        expect(find.text('Current Stock Report'), findsOneWidget);

        await tester.tap(find.text('Expiry Report'));
        await tester.pumpAndSettle();
        expect(find.text('Expiry Report (Next 90 Days)'), findsOneWidget);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('ReportsPage Sales & Finance renders cleanly at 390px mobile width', (
      tester,
    ) async {
      await _pumpReports(tester, const Size(390, 844));
      await tester.tap(find.text('Sales & Finance'));
      await tester.pumpAndSettle();
      expect(find.text('Daily Sales Report'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
