import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/app/theme/app_theme.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/dashboard/ui/dashboard_page.dart';

void main() {
  testWidgets(
    'real dashboard notifier seeds demo data and renders KPIs',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final db = AppDatabase.custom(NativeDatabase.memory());
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: DashboardPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('TODAY’S REVENUE'), findsOneWidget);
      expect(find.text('Daily revenue'), findsOneWidget);
      // Seeded demo sales exist after the dashboard built.
      final sales = await db.select(db.sales).get();
      expect(sales.length, greaterThan(300));
    },
  );
}
