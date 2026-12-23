import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/app/theme/app_theme.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/inventory/data/medicine_repository.dart';
import 'package:autopharma/features/inventory/domain/barcode_utils.dart';
import 'package:autopharma/features/inventory/domain/medicine_draft.dart';
import 'package:autopharma/features/inventory/domain/medicine_filters.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/inventory/ui/medicine_list_screen.dart';

final _now = DateTime(2026, 12, 11, 10);

Medicine _medicine({
  String id = 'm1',
  String name = 'Paracetamol',
  String? brandName,
  String? genericName,
  String? barcode,
  String? category,
  int sellPriceCents = 500,
  int stock = 10,
  int minStockLevel = 5,
  bool isActive = true,
}) => Medicine(
  id: id,
  name: name,
  sellPriceCents: sellPriceCents,
  stock: stock,
  minStockLevel: minStockLevel,
  gstRate: 12,
  prescriptionRequired: false,
  isActive: isActive,
  brandName: brandName,
  genericName: genericName,
  barcode: barcode,
  category: category,
  createdAt: _now,
  updatedAt: _now,
);

MedicineDraft _draft({
  String name = 'Paracetamol',
  int gstRate = 12,
  int sellPriceCents = 500,
  int? mrpCents,
  String? barcode,
  String? hsnCode,
  int openingStock = 0,
}) => MedicineDraft(
  name: name,
  gstRate: gstRate,
  sellPriceCents: sellPriceCents,
  mrpCents: mrpCents,
  barcode: barcode,
  hsnCode: hsnCode,
  openingStock: openingStock,
);

void main() {
  group('medicine draft validation', () {
    test('requires a name', () {
      expect(
        () => validateMedicineDraft(_draft(name: '   ')),
        throwsA(isA<ValidationException>()),
      );
    });

    test('rejects an MRP below the selling price', () {
      expect(
        () => validateMedicineDraft(_draft(sellPriceCents: 500, mrpCents: 400)),
        throwsA(isA<ValidationException>()),
      );
    });

    test('rejects unsupported GST slabs', () {
      expect(
        () => validateMedicineDraft(_draft(gstRate: 7)),
        throwsA(isA<ValidationException>()),
      );
    });

    test('rejects malformed barcodes and HSN codes', () {
      expect(
        () => validateMedicineDraft(_draft(barcode: 'ab')),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => validateMedicineDraft(_draft(hsnCode: '12A')),
        throwsA(isA<ValidationException>()),
      );
    });

    test('accepts a complete draft', () {
      validateMedicineDraft(
        _draft(barcode: '8901234500017', hsnCode: '30049099', mrpCents: 600),
      );
    });

    test('normalizes barcode whitespace', () {
      expect(BarcodeUtils.normalize('  8901234500017 '), '8901234500017');
      expect(BarcodeUtils.normalize('   '), isNull);
      expect(BarcodeUtils.isValidFormat('8901234500017'), isTrue);
      expect(BarcodeUtils.isValidFormat('89 0123'), isFalse);
    });
  });

  group('medicine master data', () {
    late AppDatabase db;
    late ProviderContainer container;
    late MedicineRepositoryImpl repository;

    setUp(() {
      db = AppDatabase.custom(NativeDatabase.memory());
      container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      repository = MedicineRepositoryImpl(db);
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    MedicineNotifier notifier() => container.read(medicineNotifierProvider.notifier);

    test('saves every master field and records opening stock as a batch', () async {
      await notifier().saveMedicine(
        MedicineDraft(
          name: '  Paracetamol  ',
          sku: ' PAR ',
          brandName: 'Calpol',
          genericName: 'Paracetamol',
          manufacturer: 'GSK',
          strength: '500 mg',
          dosageForm: 'Tablet',
          packSize: '1 x 15',
          saleUnit: 'Strip',
          hsnCode: '30049099',
          gstRate: 12,
          barcode: '8901234500017',
          prescriptionRequired: true,
          sellPriceCents: 500,
          purchasePriceCents: 300,
          mrpCents: 600,
          minStockLevel: 20,
          rackLocation: 'A1',
          category: 'Analgesic',
          openingStock: 12,
        ),
      );

      final medicine = (await repository.getAll()).single;
      expect(medicine.name, 'Paracetamol');
      expect(medicine.sku, 'PAR');
      expect(medicine.brandName, 'Calpol');
      expect(medicine.genericName, 'Paracetamol');
      expect(medicine.manufacturer, 'GSK');
      expect(medicine.strength, '500 mg');
      expect(medicine.dosageForm, 'Tablet');
      expect(medicine.packSize, '1 x 15');
      expect(medicine.saleUnit, 'Strip');
      expect(medicine.hsnCode, '30049099');
      expect(medicine.gstRate, 12);
      expect(medicine.barcode, '8901234500017');
      expect(medicine.prescriptionRequired, isTrue);
      expect(medicine.sellPriceCents, 500);
      expect(medicine.purchasePriceCents, 300);
      expect(medicine.mrpCents, 600);
      expect(medicine.minStockLevel, 20);
      expect(medicine.rackLocation, 'A1');
      expect(medicine.category, 'Analgesic');
      expect(medicine.stock, 12);

      final batches = await db.select(db.inventoryBatch).get();
      expect(batches, hasLength(1));
      expect(batches.single.quantity, 12);
      expect(batches.single.medicineId, medicine.id);
    });

    test('rejects a barcode already used by another medicine', () async {
      await notifier().saveMedicine(
        _draft(name: 'Paracetamol', barcode: '8901234500017'),
      );

      expect(
        () => notifier().saveMedicine(
          _draft(name: 'Ibuprofen', barcode: '8901234500017'),
        ),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.message,
            'message',
            contains('Barcode'),
          ),
        ),
      );
    });

    test('keeps its own barcode when editing', () async {
      await notifier().saveMedicine(
        _draft(name: 'Paracetamol', barcode: '8901234500017'),
      );
      final existing = (await repository.getAll()).single;

      await notifier().saveMedicine(
        MedicineDraft(
          id: existing.id,
          name: 'Paracetamol 650',
          barcode: '8901234500017',
          sellPriceCents: 600,
        ),
      );

      final updated = await repository.getById(existing.id);
      expect(updated!.name, 'Paracetamol 650');
      expect(updated.sellPriceCents, 600);
      expect(updated.barcode, '8901234500017');
    });

    test('deactivation hides a medicine from active and low-stock lists', () async {
      await notifier().saveMedicine(
        _draft(name: 'Zyrtec', sellPriceCents: 610),
      );
      final medicine = (await repository.getAll()).single;
      expect(await repository.getLowStock(), hasLength(1));

      await notifier().deactivate(medicine.id);

      expect(await repository.getAll(includeInactive: false), isEmpty);
      expect(await repository.getLowStock(), isEmpty);
      expect(await repository.getAll(), hasLength(1));

      await notifier().reactivate(medicine.id);
      expect(await repository.getAll(includeInactive: false), hasLength(1));
    });

    test('low stock compares stock against the per-medicine minimum', () async {
      await notifier().saveMedicine(
        MedicineDraft(name: 'Metformin', sellPriceCents: 300, openingStock: 15),
      );
      final medicine = (await repository.getAll()).single;

      await notifier().saveMedicine(
        MedicineDraft(
          id: medicine.id,
          name: 'Metformin',
          sellPriceCents: 300,
          minStockLevel: 20,
        ),
      );

      expect(await repository.getLowStock(), hasLength(1));
    });

    test('seeded catalogue carries complete master data', () async {
      await seedInventoryIfEmpty(db);
      final medicines = await repository.getAll();

      expect(medicines, hasLength(8));
      for (final medicine in medicines) {
        expect(medicine.brandName, isNotNull);
        expect(medicine.genericName, isNotNull);
        expect(medicine.manufacturer, isNotNull);
        expect(medicine.dosageForm, isNotNull);
        expect(medicine.packSize, isNotNull);
        expect(medicine.saleUnit, isNotNull);
        expect(medicine.hsnCode, isNotNull);
        expect(medicine.barcode, isNotNull);
        expect(medicine.category, isNotNull);
        expect(medicine.rackLocation, isNotNull);
        expect(medicine.purchasePriceCents, isNotNull);
        expect(medicine.mrpCents, greaterThanOrEqualTo(medicine.sellPriceCents));
        expect(MedicineDraft.gstRates, contains(medicine.gstRate));
      }
    });
  });

  group('medicine list filters', () {
    final medicines = [
      _medicine(
        id: 'a',
        name: 'Paracetamol',
        brandName: 'Calpol',
        genericName: 'Acetaminophen',
        barcode: '8901234500017',
        category: 'Analgesic',
        stock: 40,
      ),
      _medicine(
        id: 'b',
        name: 'Amoxicillin',
        brandName: 'Mox',
        category: 'Antibiotic',
        stock: 3,
        minStockLevel: 10,
      ),
      _medicine(
        id: 'c',
        name: 'Zyrtec',
        genericName: 'Cetirizine',
        category: 'Antihistamine',
        stock: 0,
        isActive: false,
      ),
    ];

    test('searches name, brand, generic name and barcode', () {
      expect(filterMedicines(medicines, query: 'calpol').map((m) => m.id), ['a']);
      expect(
        filterMedicines(medicines, query: 'cetirizine').map((m) => m.id),
        ['c'],
      );
      expect(
        filterMedicines(medicines, query: '8901234500017').map((m) => m.id),
        ['a'],
      );
    });

    test('filters by status and category', () {
      expect(
        filterMedicines(medicines, status: MedicineStatusFilter.active)
            .map((m) => m.id),
        ['a', 'b'],
      );
      expect(
        filterMedicines(medicines, status: MedicineStatusFilter.lowStock)
            .map((m) => m.id),
        ['b', 'c'],
      );
      expect(
        filterMedicines(medicines, category: 'Antibiotic').map((m) => m.id),
        ['b'],
      );
    });

    test('lists distinct categories in sorted order', () {
      expect(medicineCategories(medicines), [
        'Analgesic',
        'Antibiotic',
        'Antihistamine',
      ]);
    });
  });

  group('medicine list screen', () {
    late AppDatabase db;

    Future<void> pumpList(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: MedicineListScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    setUp(() async {
      db = AppDatabase.custom(NativeDatabase.memory());
      await seedInventoryIfEmpty(db);
    });

    tearDown(() => db.close());

    testWidgets('desktop list renders rows and filters by search and status', (
      tester,
    ) async {
      await pumpList(tester, const Size(1440, 1000));

      expect(find.text('Medicine master'), findsOneWidget);
      expect(find.text('Paracetamol'), findsOneWidget);
      expect(find.text('Amoxicillin'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('medicine-search')),
        '8901234500024',
      );
      await tester.pumpAndSettle();
      expect(find.text('Amoxicillin'), findsOneWidget);
      expect(find.text('Paracetamol'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('medicine-search')),
        '',
      );
      await tester.tap(find.byKey(const ValueKey('medicine-filter-lowStock')));
      await tester.pumpAndSettle();

      expect(find.text('Ibuprofen'), findsOneWidget);
      expect(find.text('Zyrtec'), findsOneWidget);
      expect(find.text('Paracetamol'), findsNothing);
    });

    testWidgets('phone layout renders without overflow', (tester) async {
      await pumpList(tester, const Size(390, 844));

      expect(find.text('Medicine master'), findsOneWidget);
      expect(find.text('Paracetamol'), findsOneWidget);
    });
  });
}
