import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/inventory/data/medicine_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/inventory/domain/low_stock_service.dart';

void main() {
  late AppDatabase db;
  late InventoryRepositoryImpl repository;

  setUp(() async {
    db = AppDatabase.custom(NativeDatabase.memory());
    await seedInventoryIfEmpty(db);
    repository = InventoryRepositoryImpl(db);
  });

  tearDown(() => db.close());

  group('B1 batch create/edit validation', () {
    test(
      'creates batch with manufacturing date and opening movement',
      () async {
        final batch = await repository.createBatch(
          medicineId: 'med-paracetamol',
          batchNumber: 'PAR-NEW',
          quantity: 50,
          purchasePriceCents: 300,
          sellingPriceCents: 500,
          manufacturingDate: DateTime(2026, 1, 1),
          expiryDate: DateTime(2028, 1, 1),
        );
        expect(batch.manufacturingDate, DateTime(2026, 1, 1));

        final movements = await repository.getBatchMovements(batch.id);
        expect(movements, hasLength(1));
        expect(movements.single.type, StockMovementTypes.opening);
        expect(movements.single.quantity, 50);
      },
    );

    test('rejects manufacturing date not before expiry', () async {
      await expectLater(
        () async => repository.createBatch(
          medicineId: 'med-paracetamol',
          batchNumber: 'BAD-1',
          quantity: 1,
          manufacturingDate: DateTime(2028, 1, 1),
          expiryDate: DateTime(2027, 1, 1),
        ),
        throwsA(isA<ValidationException>()),
      );
    });

    test('rejects negative quantity/price and empty batch number', () async {
      Future<void> attempt({
        String number = 'X-1',
        int qty = 1,
        int? purchase,
      }) async => repository.createBatch(
        medicineId: 'med-paracetamol',
        batchNumber: number,
        quantity: qty,
        purchasePriceCents: purchase,
      );

      await expectLater(attempt(qty: -1), throwsA(isA<ValidationException>()));
      await expectLater(
        attempt(purchase: -5),
        throwsA(isA<ValidationException>()),
      );
      await expectLater(
        attempt(number: '  '),
        throwsA(isA<ValidationException>()),
      );
    });

    test('update with quantity change writes adjustment movement', () async {
      final batch = await repository.createBatch(
        medicineId: 'med-paracetamol',
        batchNumber: 'PAR-EDIT',
        quantity: 20,
      );
      await repository.updateBatch(batch.copyWith(quantity: 35));
      final movements = await repository.getBatchMovements(batch.id);
      expect(movements.map((m) => m.quantity), [20, 15]);
      expect(movements.last.type, StockMovementTypes.adjustment);
    });
  });

  group('B2 movement ledger', () {
    test('seeded batches have opening movements', () async {
      final movements = await repository.getBatchMovements('bat-par-001');
      final opening = movements.singleWhere(
        (m) => m.type == StockMovementTypes.opening,
      );
      expect(opening.quantity, 120);
    });

    test('adjustment writes movement and totals reconcile', () async {
      final batch = await repository.createBatch(
        medicineId: 'med-ibuprofen',
        batchNumber: 'IBU-LEDGER',
        quantity: 30,
      );
      await repository.adjustStock(
        batchId: batch.id,
        reason: StockAdjustmentReason.damaged,
        input: 4,
      );
      final movements = await repository.getBatchMovements(batch.id);
      final total = movements.fold<int>(0, (s, m) => s + m.quantity);
      final current = (await repository.getBatches()).firstWhere(
        (b) => b.id == batch.id,
      );
      expect(total, current.quantity);
      expect(movements.last.type, StockMovementTypes.adjustment);
      expect(movements.last.quantity, -4);
    });

    test(
      'sale decrement writes sale movements, FEFO order preserved',
      () async {
        await repository.decrementUsableStock(
          'med-amoxicillin',
          40,
          referenceId: 'sale-test-1',
        );
        final expiredMovements = await repository.getBatchMovements(
          'bat-amx-001',
        );
        expect(
          expiredMovements.where((m) => m.type == StockMovementTypes.sale),
          isEmpty,
        );
        final healthyMovements = await repository.getBatchMovements(
          'bat-amx-002',
        );
        final sale = healthyMovements.singleWhere(
          (m) => m.type == StockMovementTypes.sale,
        );
        expect(sale.quantity, -40);
        expect(sale.referenceId, 'sale-test-1');
      },
    );

    test(
      'medicine insert with opening stock writes opening movement',
      () async {
        final medRepo = MedicineRepositoryImpl(db);
        final now = DateTime(2026);
        await medRepo.insert(
          Medicine(
            id: 'med-opening',
            name: 'Opening Med',
            sellPriceCents: 100,
            stock: 12,
            minStockLevel: 1,
            gstRate: 5,
            prescriptionRequired: false,
            isActive: true,
            createdAt: now,
            updatedAt: now,
          ),
        );
        final batches = await repository.getBatches();
        final batch = batches.firstWhere((b) => b.medicineId == 'med-opening');
        expect(batch.batchNumber, startsWith('OPEN-'));
        expect(batch.expiryDate, isNull);
        final movements = await repository.getBatchMovements(batch.id);
        expect(movements.single.type, StockMovementTypes.opening);
        expect(movements.single.quantity, 12);
      },
    );
  });

  group('B6 expired batch guards', () {
    test('correction into expired batch is rejected', () async {
      await expectLater(
        repository.adjustStock(
          batchId: 'bat-amx-001',
          reason: StockAdjustmentReason.correction,
          input: 10,
        ),
        throwsA(isA<ValidationException>()),
      );
    });

    test('adding stock to expired batch is rejected', () async {
      await expectLater(
        repository.adjustStock(
          batchId: 'bat-amx-001',
          reason: StockAdjustmentReason.other,
          input: 5,
        ),
        throwsA(isA<ValidationException>()),
      );
    });

    test('expired write-off reason is allowed', () async {
      await repository.adjustStock(
        batchId: 'bat-amx-001',
        reason: StockAdjustmentReason.expired,
        input: 60,
      );
      final batch = (await repository.getBatches()).firstWhere(
        (b) => b.id == 'bat-amx-001',
      );
      expect(batch.quantity, 0);
    });

    test('selling from an expired-only medicine fails', () async {
      await repository.createBatch(
        medicineId: 'med-zyrtec',
        batchNumber: 'EXPIRED-ONLY',
        quantity: 5,
        expiryDate: DateTime.now().subtract(const Duration(days: 1)),
      );
      // Drain zyrtec usable stock via FEFO, then the expired batch remains.
      final zyrtec = (await repository.getInventoryItems()).firstWhere(
        (i) => i.medicine.id == 'med-zyrtec',
      );
      await repository.decrementUsableStock('med-zyrtec', zyrtec.usableUnits);
      await expectLater(
        repository.decrementUsableStock('med-zyrtec', 1),
        throwsA(isA<ValidationException>()),
      );
    });
  });

  group('B4 physical stock count', () {
    test(
      'draft snapshots system quantities and persists counted qty',
      () async {
        final count = await repository.createOrGetDraftStockCount();
        final again = await repository.createOrGetDraftStockCount();
        expect(again.id, count.id);

        final lines = await repository.getStockCountLines(count.id);
        expect(lines.length, 12);
        final par = lines.firstWhere((l) => l.batchId == 'bat-par-001');
        expect(par.systemQuantity, 120);
        expect(par.countedQuantity, isNull);

        await repository.setCountedQuantity(par.id, 100);
        final updated = await repository.getStockCountLines(count.id);
        expect(updated.firstWhere((l) => l.id == par.id).countedQuantity, 100);
      },
    );

    test(
      'apply writes physical corrections and syncs medicine stock',
      () async {
        final count = await repository.createOrGetDraftStockCount();
        final lines = await repository.getStockCountLines(count.id);
        final par001 = lines.firstWhere((l) => l.batchId == 'bat-par-001');
        await repository.setCountedQuantity(par001.id, 100);

        final corrected = await repository.applyStockCount(count.id);
        expect(corrected, 1);

        final batch = (await repository.getBatches()).firstWhere(
          (b) => b.id == 'bat-par-001',
        );
        expect(batch.quantity, 100);

        final movements = await repository.getBatchMovements('bat-par-001');
        final correction = movements.lastWhere(
          (m) => m.type == StockMovementTypes.physicalCorrection,
        );
        expect(correction.quantity, -20);

        final paracetamol = (await repository.getInventoryItems()).firstWhere(
          (i) => i.medicine.id == 'med-paracetamol',
        );
        // PAR-001 (100) + PAR-002 (18) usable.
        expect(paracetamol.medicine.stock, 118);

        await expectLater(
          repository.applyStockCount(count.id),
          throwsA(isA<ValidationException>()),
        );
      },
    );

    test('negative counted quantity is rejected', () async {
      final count = await repository.createOrGetDraftStockCount();
      final lines = await repository.getStockCountLines(count.id);
      await expectLater(
        repository.setCountedQuantity(lines.first.id, -1),
        throwsA(isA<ValidationException>()),
      );
    });
  });

  group('B5 outgoing visibility', () {
    test('outgoing sums sale movements since a date', () async {
      expect(await repository.getOutgoingUnitsSince(DateTime(2000)), 0);
      await repository.decrementUsableStock('med-amoxicillin', 10);
      expect(
        await repository.getOutgoingUnitsSince(
          DateTime.now().subtract(const Duration(days: 1)),
        ),
        10,
      );
      expect(
        await repository.getOutgoingUnitsSince(
          DateTime.now().add(const Duration(days: 1)),
        ),
        0,
      );
    });
  });

  group('B7 low stock service', () {
    test(
      'alerts use usable stock, include out-of-stock, sorted emptiest first',
      () async {
        final items = await repository.getInventoryItems();
        final alerts = LowStockService.alertsForItems(items);
        final names = alerts.map((a) => a.medicine.name).toList();

        expect(names, containsAll(<String>['Ibuprofen', 'Zyrtec', 'Insulin']));
        expect(names, isNot(contains('Paracetamol')));
        expect(alerts.first.medicine.name, 'Insulin'); // 0 usable, emptiest
        expect(alerts.first.isOutOfStock, isTrue);
        expect(alerts.first.shortfall, 5);

        final ibuprofen = alerts.firstWhere(
          (a) => a.medicine.name == 'Ibuprofen',
        );
        expect(ibuprofen.usableUnits, 8);
        expect(ibuprofen.minStockLevel, 10);
        expect(ibuprofen.shortfall, 2);
      },
    );
  });
}
