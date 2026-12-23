import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:autopharma/app/app.dart';

void main() {
  testWidgets('desktop shell renders sidebar, header and dashboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: AutopharmaApp()));
    await tester.pumpAndSettle();

    // Sidebar + brand + nav labels.
    expect(find.text('Pharmaxy'), findsOneWidget);
    expect(find.text('POS Billing'), findsOneWidget);
    // Top header shows the active page title.
    expect(find.text('Dashboard'), findsWidgets);
    // Dashboard page header (shown in loading, error and data states).
    expect(find.text('Overview'), findsWidgets);
  });
}
