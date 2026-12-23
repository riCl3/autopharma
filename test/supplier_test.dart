import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/data/demo_data_service.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/suppliers/data/supplier_repository.dart';
import 'package:autopharma/features/suppliers/data/suppliers_seed.dart';
import 'package:autopharma/features/suppliers/domain/supplier_draft.dart';

void main() {
  late AppDatabase db;
  late SupplierRepositoryImpl repository;

  setUp(() async {
    db = AppDatabase.custom(NativeDatabase.memory());
    await seedSuppliersIfEmpty(db);
    repository = SupplierRepositoryImpl(db);
  });

  tearDown(() => db.close());

  Supplier supplier({
    String id = 'sup-test',
    String name = 'Test Supplier',
    String? phone,
    String? gstin,
    int? creditLimitCents,
    int opening = 0,
  }) {
    final now = DateTime(2026);
    return Supplier(
      id: id,
      name: name,
      phone: phone,
      gstin: gstin,
      creditLimitCents: creditLimitCents,
      paymentTermsDays: 30,
      openingBalanceCents: opening,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('seed data (S6)', () {
    test('three suppliers seeded, one over credit limit', () async {
      final all = await repository.getAll();
      expect(all, hasLength(3));

      final pharmalink = await repository.getBalance('sup-pharmalink');
      expect(pharmalink.outstandingCents, 250000);
      expect(pharmalink.isOverCreditLimit, isTrue);
      expect(pharmalink.availableCreditCents, -150000);

      final sunrise = await repository.getBalance('sup-sunrise');
      expect(sunrise.openingCents, 50000);
      expect(sunrise.paymentsCents, 20000);
      expect(sunrise.outstandingCents, 30000);
      expect(sunrise.creditLimitCents, isNull);
      expect(sunrise.availableCreditCents, isNull);
    });

    test(
      'seeding is idempotent via DemoDataService reset integration',
      () async {
        final service = DemoDataService(db);
        await service.seedIfEmpty();
        await service.seedIfEmpty();
        expect(await repository.getAll(), hasLength(3));
      },
    );
  });

  group('outstanding math (S2)', () {
    test('outstanding = opening - payments; ledger balance matches', () async {
      await repository.insert(
        supplier(id: 'sup-math', opening: 100000, creditLimitCents: 80000),
      );
      await repository.recordPayment(
        SupplierPayment(
          id: '',
          supplierId: 'sup-math',
          amountCents: 30000,
          mode: 'upi',
          date: DateTime(2026, 2, 1),
          createdAt: DateTime(2026, 2, 1),
        ),
      );

      final balance = await repository.getBalance('sup-math');
      expect(balance.outstandingCents, 70000);
      expect(balance.isOverCreditLimit, isFalse);
      expect(balance.availableCreditCents, 10000);

      await repository.recordPayment(
        SupplierPayment(
          id: '',
          supplierId: 'sup-math',
          amountCents: 20000,
          mode: 'cash',
          date: DateTime(2026, 3, 1),
          createdAt: DateTime(2026, 3, 1),
        ),
      );
      final after = await repository.getBalance('sup-math');
      expect(after.outstandingCents, 50000);

      final ledger = await repository.getLedger('sup-math');
      expect(ledger, hasLength(3));
      expect(ledger.first.label, 'Opening balance');
      expect(ledger.last.balanceCents, after.outstandingCents);
      expect(ledger[1].deltaCents, -30000);
    });

    test('ledger includes purchases and purchase returns', () async {
      await seedInventoryIfEmpty(db);
      final purchases = PurchaseRepositoryImpl(db);
      final before = await repository.getBalance('sup-mediserve');
      final purchase = await purchases.createPurchase(
        CreatePurchaseInput(
          supplierId: 'sup-mediserve',
          invoiceDate: DateTime(2026, 5, 1),
          paidCents: 1000,
          items: const [
            PurchaseItemInput(
              medicineId: 'med-paracetamol',
              batchNumber: 'PAR-LED',
              quantity: 10,
              rateCents: 300,
              gstRate: 12,
            ),
          ],
        ),
      );
      final item = (await purchases.getItems(purchase.id)).single;
      await purchases.createPurchaseReturn(
        purchaseId: purchase.id,
        date: DateTime(2026, 5, 2),
        lines: [PurchaseReturnLineInput(purchaseItemId: item.id, quantity: 2)],
      );

      final after = await repository.getBalance('sup-mediserve');
      final ledger = await repository.getLedger('sup-mediserve');
      expect(ledger.any((e) => e.label.startsWith('Purchase PUR/')), isTrue);
      expect(
        ledger.any((e) => e.label.startsWith('Purchase return PR/')),
        isTrue,
      );
      expect(ledger.last.balanceCents, after.outstandingCents);
      expect(after.outstandingCents, greaterThan(before.outstandingCents));
    });

    test('overpayment creates an advance (negative outstanding)', () async {
      await repository.insert(supplier(id: 'sup-adv', opening: 1000));
      await repository.recordPayment(
        SupplierPayment(
          id: '',
          supplierId: 'sup-adv',
          amountCents: 5000,
          mode: 'bank',
          date: DateTime(2026),
          createdAt: DateTime(2026),
        ),
      );
      final balance = await repository.getBalance('sup-adv');
      expect(balance.outstandingCents, -4000);
      expect(balance.isAdvance, isTrue);
    });

    test('payment validation rejects zero/negative and bad modes', () async {
      SupplierPayment pay(int amount, String mode) => SupplierPayment(
        id: '',
        supplierId: 'sup-mediserve',
        amountCents: amount,
        mode: mode,
        date: DateTime(2026),
        createdAt: DateTime(2026),
      );
      await expectLater(
        () async => repository.recordPayment(pay(0, 'cash')),
        throwsA(isA<ValidationException>()),
      );
      await expectLater(
        () async => repository.recordPayment(pay(-100, 'cash')),
        throwsA(isA<ValidationException>()),
      );
      await expectLater(
        () async => repository.recordPayment(pay(100, 'barter')),
        throwsA(isA<ValidationException>()),
      );
      await expectLater(
        () async => repository.recordPayment(
          SupplierPayment(
            id: '',
            supplierId: 'no-such-supplier',
            amountCents: 100,
            mode: 'cash',
            date: DateTime(2026),
            createdAt: DateTime(2026),
          ),
        ),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('duplicate guards (S2)', () {
    test('duplicate GSTIN (case-insensitive) is rejected', () async {
      await repository.insert(supplier(id: 'sup-g1', gstin: '29AAECP9999H1Z3'));
      await expectLater(
        () async =>
            repository.insert(supplier(id: 'sup-g2', gstin: '29AAECP9999H1Z3')),
        throwsA(isA<ValidationException>()),
      );
      expect(
        await repository.gstinExists('29aaecp9999h1z3', excludeId: 'sup-g1'),
        isFalse,
      );
    });

    test('duplicate phone is rejected', () async {
      await repository.insert(supplier(id: 'sup-p1', phone: '9000000001'));
      await expectLater(
        () async =>
            repository.insert(supplier(id: 'sup-p2', phone: '9000000001')),
        throwsA(isA<ValidationException>()),
      );
    });

    test('same supplier may keep its own GSTIN/phone on update', () async {
      final saved = await repository.insert(
        supplier(id: 'sup-u1', phone: '9000000002', gstin: '29AAECP9999H1Z3'),
      );
      await repository.update(saved.copyWith(name: 'Renamed'));
      final loaded = await repository.getById('sup-u1');
      expect(loaded?.name, 'Renamed');
    });
  });

  group('draft validation', () {
    test('name required, GSTIN format, negatives rejected', () {
      expect(
        () => validateSupplierDraft(const SupplierDraft(name: '  ')),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => validateSupplierDraft(
          const SupplierDraft(name: 'X', gstin: 'not-a-gstin'),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => validateSupplierDraft(
          const SupplierDraft(name: 'X', creditLimitCents: -1),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => validateSupplierDraft(
          const SupplierDraft(name: 'X', openingBalanceCents: -100),
        ),
        throwsA(isA<ValidationException>()),
      );
      // Valid GSTIN passes.
      validateSupplierDraft(
        const SupplierDraft(name: 'X', gstin: '29AAECP9999H1Z3'),
      );
    });
  });

  group('deactivate', () {
    test('inactive suppliers excluded from active list', () async {
      await repository.setActive('sup-mediserve', false);
      final active = await repository.getAll(includeInactive: false);
      expect(active.map((s) => s.id), isNot(contains('sup-mediserve')));
      expect(await repository.getAll(), hasLength(3));
    });
  });
}
