import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/app/app.dart';
import 'package:autopharma/app/routes.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/data/demo_data_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/settings/ui/settings_page.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.custom(NativeDatabase.memory());
    await DemoDataService(db).seedIfEmpty();
  });

  tearDown(() async {
    appRouter.go('/');
    await db.close();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const AutopharmaApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sidebar shows grouped navigation sections', (tester) async {
    await pumpApp(tester);
    expect(find.text('OVERVIEW'), findsOneWidget);
    expect(find.text('OPERATIONS'), findsOneWidget);
    expect(find.text('TRANSACTIONS'), findsOneWidget);
    expect(find.text('INSIGHTS'), findsOneWidget);
    expect(find.text('GENERAL'), findsOneWidget);
  });

  testWidgets('/pos reaches the real POS screen (not a placeholder)', (
    tester,
  ) async {
    await pumpApp(tester);
    appRouter.go('/pos');
    await tester.pumpAndSettle();
    expect(find.text('Point of Sale'), findsWidgets);
    expect(find.textContaining('coming in a later milestone'), findsNothing);
  });

  testWidgets('/sales and /sales/history reach sales history', (tester) async {
    await pumpApp(tester);
    appRouter.go('/sales');
    await tester.pumpAndSettle();
    expect(find.text('Sales History'), findsWidgets);

    appRouter.go('/sales/history');
    await tester.pumpAndSettle();
    expect(find.text('Sales History'), findsWidgets);
  });

  testWidgets('/inventory/count reaches the stock count screen', (
    tester,
  ) async {
    await pumpApp(tester);
    appRouter.go('/inventory/count');
    await tester.pumpAndSettle();
    expect(find.text('Physical stock count'), findsWidgets);
    expect(find.textContaining('Apply stock count'), findsWidgets);
  });

  testWidgets('/suppliers reaches the supplier list and profile', (
    tester,
  ) async {
    await pumpApp(tester);
    appRouter.go('/suppliers');
    await tester.pumpAndSettle();
    expect(find.text('Suppliers'), findsWidgets);
    expect(find.text('MediServe Distributors'), findsOneWidget);

    appRouter.go('/suppliers/sup-pharmalink');
    await tester.pumpAndSettle();
    expect(find.text('PharmaLink Agencies'), findsWidgets);
    expect(find.textContaining('Over credit limit'), findsWidgets);
  });

  testWidgets('/purchases reaches list, entry and detail', (tester) async {
    await pumpApp(tester);
    appRouter.go('/purchases');
    await tester.pumpAndSettle();
    expect(find.text('Purchases'), findsWidgets);
    expect(find.text('Pending payments'), findsOneWidget);

    appRouter.go('/purchases/new');
    await tester.pumpAndSettle();
    expect(find.text('New Purchase'), findsWidgets);
    expect(find.text('Add item'), findsOneWidget);
  });

  testWidgets('/customers reaches the customer list and profile', (
    tester,
  ) async {
    await db
        .into(db.customers)
        .insert(
          Customer(
            id: 'cust-route-1',
            name: 'Route Customer',
            openingBalanceCents: 0,
            createdAt: DateTime(2026),
          ),
        );
    await pumpApp(tester);
    appRouter.go('/customers');
    await tester.pumpAndSettle();
    expect(find.text('Customers'), findsWidgets);

    appRouter.go('/customers/cust-route-1');
    await tester.pumpAndSettle();
    expect(find.text('Route Customer'), findsWidgets);
    expect(find.text('Purchase history'), findsOneWidget);
  });

  testWidgets('/settings reaches the real settings page', (tester) async {
    await pumpApp(tester);
    appRouter.go('/settings');
    await tester.pumpAndSettle();
    expect(find.text('Settings & Backup'), findsWidgets);
    expect(find.text('Store profile'), findsOneWidget);
    final settingsScroll = find.descendant(
      of: find.byType(SettingsPage),
      matching: find.byType(Scrollable),
    ).first;
    await tester.scrollUntilVisible(
      find.text('Data safety — Backup & Restore'),
      400,
      scrollable: settingsScroll,
    );
    expect(find.text('Data safety — Backup & Restore'), findsOneWidget);
  });

  testWidgets('/prescriptions and /expiry reach real screens (not placeholders)', (
    tester,
  ) async {
    await pumpApp(tester);
    appRouter.go('/prescriptions');
    await tester.pumpAndSettle();
    expect(find.text('Prescriptions'), findsWidgets);
    expect(find.text('New Prescription'), findsOneWidget);
    expect(find.textContaining('later milestone'), findsNothing);

    appRouter.go('/expiry');
    await tester.pumpAndSettle();
    expect(find.text('Expiry Management'), findsWidgets);
    expect(find.text('Expired stock'), findsOneWidget);
    expect(find.textContaining('later milestone'), findsNothing);
  });
}
