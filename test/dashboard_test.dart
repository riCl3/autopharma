import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/app/theme/app_theme.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/features/dashboard/data/dashboard_repository.dart';
import 'package:autopharma/features/dashboard/domain/dashboard_notifier.dart';
import 'package:autopharma/features/dashboard/ui/dashboard_page.dart';

class _FakeDashboardNotifier extends DashboardNotifier {
  _FakeDashboardNotifier(this._view);

  final DashboardViewState _view;

  @override
  Future<DashboardViewState> build() async => _view;
}

DashboardViewState _sampleView() {
  final now = DateTime.now();
  Medicine med(String id, String name, int stock) => Medicine(
    id: id,
    name: name,
    sellPriceCents: 500,
    stock: stock,
    minStockLevel: 10,
    gstRate: 12,
    prescriptionRequired: false,
    isActive: true,
    createdAt: now,
    updatedAt: now,
  );

  final daily = [
    for (var i = 29; i >= 0; i--)
      DailySale(
        date: now.subtract(Duration(days: i)),
        cents: i == 0 ? 4200 : 2000,
      ),
  ];

  return DashboardViewState(
    stats: DashboardStats(
      totalMedicines: 42,
      lowStockCount: 2,
      lowStockMedicines: [
        med('m1', 'Paracetamol', 0),
        med('m2', 'Amoxicillin', 4),
      ],
      totalSalesCount: 17,
      todaySalesCount: 3,
      totalRevenueCents: 123456,
      todayRevenueCents: 4200,
      recentSales: [
        Sale(
          id: 's1',
          totalCents: 4200,
          subtotalCents: 4200,
          discountCents: 0,
          taxableCents: 0,
          taxCents: 0,
          roundOffCents: 0,
          paidCents: 0,
          dueCents: 0,
          status: 'completed',
          saleDate: now,
          createdAt: now,
        ),
      ],
    ),
    daily: daily,
  );
}

Future<void> _pumpDashboard(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dashboardNotifierProvider.overrideWith(
          () => _FakeDashboardNotifier(_sampleView()),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: DashboardPage()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('desktop dashboard renders KPIs, chart and attention list', (
    tester,
  ) async {
    await _pumpDashboard(tester, const Size(1400, 900));

    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('TODAY’S REVENUE'), findsOneWidget);
    expect(find.text(CurrencyUtils.format(4200)), findsWidgets);
    expect(find.text('Needs attention'), findsOneWidget);
    expect(find.text('Paracetamol'), findsOneWidget);
    expect(find.text('Out'), findsOneWidget);
    expect(find.text('Recent sales'), findsOneWidget);

    // The 30D segment is functional, not decorative.
    await tester.tap(find.text('30D'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile dashboard stacks without overflowing', (tester) async {
    await _pumpDashboard(tester, const Size(390, 844));

    expect(find.text('TODAY’S REVENUE'), findsOneWidget);
    // Panels stack below the fold on narrow widths; the first data
    // section must still build without layout exceptions.
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Needs attention'), 300);
    expect(find.text('Needs attention'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
