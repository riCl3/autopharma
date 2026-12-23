import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/app/app.dart';
import 'package:autopharma/app/theme/app_theme.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/inventory/ui/inventory_page.dart';

void main() {
  late AppDatabase db;
  late InventoryRepositoryImpl repository;

  setUp(() async {
    db = AppDatabase.custom(NativeDatabase.memory());
    await seedInventoryIfEmpty(db);
    repository = InventoryRepositoryImpl(db);
  });

  tearDown(() => db.close());

  group('batch-level inventory rules', () {
    test('expired batches do not count as usable stock', () async {
      final items = await repository.getInventoryItems();
      final amoxicillin = items.firstWhere(
        (i) => i.medicine.name == 'Amoxicillin',
      );

      expect(amoxicillin.totalUnits, 100);
      expect(amoxicillin.usableUnits, 40);
      expect(amoxicillin.expiredBatchCount, 1);
    });

    test('low stock and out of stock use total usable stock', () async {
      final items = await repository.getInventoryItems();
      final lowStock = items
          .where((i) => i.isLowStock)
          .map((i) => i.medicine.name)
          .toSet();
      final outOfStock = items
          .where((i) => i.isOutOfStock)
          .map((i) => i.medicine.name)
          .toSet();

      expect(lowStock, containsAll(<String>['Ibuprofen', 'Zyrtec']));
      expect(outOfStock, {'Insulin'});
    });

    test('expiry windows filter batches correctly', () async {
      final batches = await repository.getBatches();
      final expired = batches
          .where((b) => isBatchExpired(b.expiryDate))
          .map((b) => b.batchNumber)
          .toList();
      final within30 = batches
          .where((b) => isNearExpiry(b, withinDays: 30))
          .map((b) => b.batchNumber)
          .toList();
      final within90 = batches
          .where((b) => isNearExpiry(b, withinDays: 90))
          .map((b) => b.batchNumber)
          .toList();

      expect(expired, ['AMX-001']);
      expect(within30, containsAll(<String>['PAR-002', 'VIT-002', 'ZTC-001']));
      expect(within90, containsAll(<String>['OMP-001', 'AMX-002']));
    });
  });

  group('stock adjustments', () {
    test('damaged removal reduces the batch and is persisted', () async {
      await repository.adjustStock(
        batchId: 'bat-par-001',
        reason: StockAdjustmentReason.damaged,
        input: 20,
      );

      final batches = await repository.getBatches();
      final batch = batches.firstWhere((b) => b.id == 'bat-par-001');
      expect(batch.quantity, 100);

      final adjustments = await repository.getAdjustments();
      final adjustment = adjustments.first;
      expect(adjustment.batchId, 'bat-par-001');
      expect(adjustment.quantity, -20);
      expect(adjustment.reason, 'damaged');

      final medicines = await repository.getMedicines();
      final medicine = medicines.firstWhere((m) => m.id == 'med-paracetamol');
      expect(medicine.stock, 118);
    });

    test('physical stock correction sets the new quantity', () async {
      await repository.adjustStock(
        batchId: 'bat-ztc-001',
        reason: StockAdjustmentReason.correction,
        input: 7,
      );

      final batches = await repository.getBatches();
      final batch = batches.firstWhere((b) => b.id == 'bat-ztc-001');
      expect(batch.quantity, 7);
    });

    test('cannot remove more than the batch contains', () async {
      await expectLater(
        repository.adjustStock(
          batchId: 'bat-ibu-001',
          reason: StockAdjustmentReason.damaged,
          input: 99,
        ),
        throwsA(isA<ValidationException>()),
      );
    });

    test('negative stock is never allowed', () async {
      await expectLater(
        repository.adjustStock(
          batchId: 'bat-ztc-001',
          reason: StockAdjustmentReason.other,
          input: -10,
        ),
        throwsA(isA<ValidationException>()),
      );

      final batches = await repository.getBatches();
      final batch = batches.firstWhere((b) => b.id == 'bat-ztc-001');
      expect(batch.quantity, 3);
    });
  });

  group('expired batches cannot be sold', () {
    test('decrement skips expired batches and keeps them untouched', () async {
      await expectLater(
        repository.decrementUsableStock('med-amoxicillin', 41),
        throwsA(isA<ValidationException>()),
      );

      await repository.decrementUsableStock('med-amoxicillin', 40);

      final batches = await repository.getBatches();
      final expired = batches.firstWhere((b) => b.id == 'bat-amx-001');
      final usable = batches.firstWhere((b) => b.id == 'bat-amx-002');

      // The expired batch was never touched by the sale.
      expect(expired.quantity, 60);
      expect(usable.quantity, 0);

      final medicines = await repository.getMedicines();
      final medicine = medicines.firstWhere((m) => m.id == 'med-amoxicillin');
      expect(medicine.stock, 0);
    });
  });

  group('inventory page', () {
    testWidgets('renders batch rows and filters by expiry', (tester) async {
      tester.view.physicalSize = const Size(1500, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: InventoryPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Inventory control'), findsOneWidget);
      expect(find.text('Available units'), findsOneWidget);
      expect(find.text('PAR-001'), findsOneWidget);
      expect(find.text('AMX-001'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('inventory-filter-expired')));
      await tester.pumpAndSettle();

      expect(find.text('AMX-001'), findsOneWidget);
      expect(find.text('PAR-001'), findsNothing);
    });
  });

  group('theme', () {
    testWidgets('header toggle switches between light and dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const ProviderScope(child: AutopharmaApp()));
      await tester.pumpAndSettle();

      MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));

      expect(app().themeMode, ThemeMode.light);

      await tester.tap(find.byTooltip('Switch to dark theme'));
      await tester.pumpAndSettle();

      expect(app().themeMode, ThemeMode.dark);
    });
  });
}
