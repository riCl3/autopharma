import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/data/demo_data_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/purchases/data/purchases_seed.dart';
import 'package:autopharma/features/suppliers/data/supplier_repository.dart';
import 'package:autopharma/features/suppliers/data/suppliers_seed.dart';

void main() {
  late AppDatabase db;
  late PurchaseRepositoryImpl purchases;
  late InventoryRepositoryImpl inventory;
  late SupplierRepositoryImpl suppliers;

  setUp(() async {
    db = AppDatabase.custom(NativeDatabase.memory());
    await seedInventoryIfEmpty(db);
    await seedSuppliersIfEmpty(db);
    purchases = PurchaseRepositoryImpl(db);
    inventory = InventoryRepositoryImpl(db);
    suppliers = SupplierRepositoryImpl(db);
  });

  tearDown(() => db.close());

  CreatePurchaseInput input({
    String supplierId = 'sup-mediserve',
    int paidCents = 0,
    List<PurchaseItemInput> items = const [
      PurchaseItemInput(
        medicineId: 'med-paracetamol',
        batchNumber: 'PAR-900',
        quantity: 10,
        rateCents: 300,
        gstRate: 12,
      ),
    ],
  }) => CreatePurchaseInput(
    supplierId: supplierId,
    items: items,
    paidCents: paidCents,
    paymentMode: 'bank',
  );

  group('create purchase (P4-P3)', () {
    test(
      'totals use GST-exclusive rates via GstUtils; doc number allocated',
      () async {
        final purchase = await purchases.createPurchase(input());
        expect(purchase.docNumber, startsWith('PUR/'));
        // 10 × ₹3.00 = ₹30.00 net; 12% GST = ₹3.60; total ₹33.60.
        expect(purchase.subtotalCents, 3000);
        expect(purchase.taxCents, 360);
        expect(purchase.totalCents, 3360);

        final items = await purchases.getItems(purchase.id);
        expect(items.single.batchId, isNotNull);
        expect(items.single.lineTotalCents, 3360);
      },
    );

    test('creates batch, writes purchase movement, syncs stock', () async {
      final purchase = await purchases.createPurchase(input());
      final items = await purchases.getItems(purchase.id);
      final movements = await inventory.getBatchMovements(
        items.single.batchId!,
      );
      expect(movements.single.type, StockMovementTypes.purchase);
      expect(movements.single.quantity, 10);

      final med = (await inventory.getInventoryItems()).firstWhere(
        (i) => i.medicine.id == 'med-paracetamol',
      );
      // Seeded usable 138 + 10 new.
      expect(med.usableUnits, 148);
    });

    test('same batch number merges quantity (incl. free qty)', () async {
      await purchases.createPurchase(
        input(
          items: const [
            PurchaseItemInput(
              medicineId: 'med-paracetamol',
              batchNumber: 'PAR-001',
              quantity: 5,
              freeQuantity: 2,
              rateCents: 300,
              gstRate: 12,
            ),
          ],
        ),
      );
      final par001 = (await inventory.getBatches()).firstWhere(
        (b) => b.id == 'bat-par-001',
      );
      expect(par001.quantity, 127);
    });

    test(
      'paid amount records a supplier payment and payable reflects it',
      () async {
        final before = await suppliers.getBalance('sup-mediserve');
        final purchase = await purchases.createPurchase(input(paidCents: 1000));
        expect(purchase.paidCents, 1000);

        final after = await suppliers.getBalance('sup-mediserve');
        // Payable rises by total 3360, falls by the 1000 payment.
        expect(after.outstandingCents - before.outstandingCents, 3360 - 1000);
        final payments = await suppliers.getPayments('sup-mediserve');
        expect(
          payments.any(
            (p) => p.amountCents == 1000 && p.note!.contains('PUR/'),
          ),
          isTrue,
        );
      },
    );

    test(
      'validation: inactive supplier, unknown medicine, bad gst, mfg>=expiry',
      () async {
        await suppliers.setActive('sup-mediserve', false);
        await expectLater(
          () async => purchases.createPurchase(input()),
          throwsA(isA<ValidationException>()),
        );
        await suppliers.setActive('sup-mediserve', true);

        await expectLater(
          () async => purchases.createPurchase(
            input(
              items: const [
                PurchaseItemInput(
                  medicineId: 'no-such-med',
                  batchNumber: 'X',
                  quantity: 1,
                  rateCents: 100,
                ),
              ],
            ),
          ),
          throwsA(isA<DatabaseException>()),
        );

        await expectLater(
          () async => purchases.createPurchase(
            input(
              items: [
                PurchaseItemInput(
                  medicineId: 'med-paracetamol',
                  batchNumber: 'X',
                  quantity: 1,
                  rateCents: 100,
                  gstRate: 7,
                ),
              ],
            ),
          ),
          throwsA(isA<ArgumentError>()),
        );

        await expectLater(
          () async => purchases.createPurchase(
            input(
              items: [
                PurchaseItemInput(
                  medicineId: 'med-paracetamol',
                  batchNumber: 'X',
                  quantity: 1,
                  rateCents: 100,
                  manufacturingDate: DateTime(2028),
                  expiryDate: DateTime(2027),
                ),
              ],
            ),
          ),
          throwsA(isA<ValidationException>()),
        );
      },
    );
  });

  group('pending payments (P4-P8)', () {
    test('unpaid purchase appears; recording payment clears it', () async {
      final purchase = await purchases.createPurchase(input());
      var pending = await purchases.getPendingPurchases();
      expect(pending.map((p) => p.purchase.id), contains(purchase.id));

      await purchases.recordPurchasePayment(
        purchaseId: purchase.id,
        amountCents: 3360,
        mode: 'upi',
      );
      pending = await purchases.getPendingPurchases();
      expect(pending.map((p) => p.purchase.id), isNot(contains(purchase.id)));

      final saved = await purchases.getById(purchase.id);
      expect(saved?.paidCents, 3360);
    });

    test('partial payment leaves the remainder due', () async {
      final purchase = await purchases.createPurchase(input());
      await purchases.recordPurchasePayment(
        purchaseId: purchase.id,
        amountCents: 1000,
        mode: 'cash',
      );
      final pending = await purchases.getPendingPurchases();
      final entry = pending.firstWhere((p) => p.purchase.id == purchase.id);
      expect(entry.dueCents, 2360);
    });
  });

  group('purchase returns (P4-P7)', () {
    test('return decrements batch, writes movement, reduces payable', () async {
      final purchase = await purchases.createPurchase(input());
      final item = (await purchases.getItems(purchase.id)).single;
      final balanceBefore = await suppliers.getBalance('sup-mediserve');

      final created = await purchases.createPurchaseReturn(
        purchaseId: purchase.id,
        lines: [PurchaseReturnLineInput(purchaseItemId: item.id, quantity: 4)],
        reason: 'Damaged cartons',
      );
      // 4 × ₹3.36 gross = ₹13.44 credit.
      expect(created.totalCents, 1344);
      expect(created.docNumber, startsWith('PR/'));

      final balanceAfter = await suppliers.getBalance('sup-mediserve');
      expect(
        balanceBefore.outstandingCents - balanceAfter.outstandingCents,
        1344,
      );

      expect(await purchases.getReturnableQuantity(item.id), 6);
      final movements = await inventory.getBatchMovements(item.batchId!);
      expect(
        movements.any(
          (m) =>
              m.type == StockMovementTypes.purchaseReturn && m.quantity == -4,
        ),
        isTrue,
      );
    });

    test('over-return is blocked', () async {
      final purchase = await purchases.createPurchase(input());
      final item = (await purchases.getItems(purchase.id)).single;
      await expectLater(
        () async => purchases.createPurchaseReturn(
          purchaseId: purchase.id,
          lines: [
            PurchaseReturnLineInput(purchaseItemId: item.id, quantity: 11),
          ],
        ),
        throwsA(isA<ValidationException>()),
      );
    });
  });

  group('purchase orders (P4-P2)', () {
    test('partial receipt updates received qty and status', () async {
      final order = await purchases.createPurchaseOrder(
        supplierId: 'sup-mediserve',
        items: const [
          PurchaseItemInput(
            medicineId: 'med-omeprazole',
            batchNumber: '',
            quantity: 50,
            rateCents: 500,
            gstRate: 12,
          ),
        ],
      );
      expect(order.docNumber, startsWith('PO/'));
      expect(order.status, 'open');

      final orderItem = (await purchases.getPurchaseOrderItems(
        order.id,
      )).single;
      await purchases.createPurchase(
        CreatePurchaseInput(
          supplierId: 'sup-mediserve',
          purchaseOrderId: order.id,
          items: [
            PurchaseItemInput(
              medicineId: 'med-omeprazole',
              batchNumber: 'OMP-001',
              quantity: 20,
              rateCents: 500,
              gstRate: 12,
              purchaseOrderItemId: orderItem.id,
            ),
          ],
        ),
      );

      final updatedItem = (await purchases.getPurchaseOrderItems(
        order.id,
      )).single;
      expect(updatedItem.receivedQuantity, 20);
      expect(await inventory.getIncomingOrderedUnits(), 30);
      final orders = await purchases.getPurchaseOrders();
      expect(
        orders.singleWhere((o) => o.id == order.id).status,
        'partially_received',
      );
    });

    test('attachmentPath persists and can be updated', () async {
      final purchase = await purchases.createPurchase(
        CreatePurchaseInput(
          supplierId: 'sup-mediserve',
          attachmentPath: '/tmp/inv_1.pdf',
          items: const [
            PurchaseItemInput(
              medicineId: 'med-paracetamol',
              batchNumber: 'PAR-ATT',
              quantity: 5,
              rateCents: 300,
              gstRate: 12,
            ),
          ],
        ),
      );
      expect(purchase.attachmentPath, '/tmp/inv_1.pdf');

      await purchases.setAttachmentPath(purchase.id, '/tmp/inv_2.pdf');
      final reloaded = await purchases.getById(purchase.id);
      expect(reloaded?.attachmentPath, '/tmp/inv_2.pdf');
    });
  });

  group('seed (P4-P9)', () {
    test('seeds overdue, partial and PO purchases via repository', () async {
      await seedPurchasesIfEmpty(db);
      final all = await purchases.getPurchases();
      expect(all.length, greaterThanOrEqualTo(4));

      final pending = await purchases.getPendingPurchases();
      expect(pending.any((p) => p.isOverdue), isTrue);
      final overdue = pending.firstWhere((p) => p.isOverdue);
      expect(overdue.supplierName, 'PharmaLink Agencies');
      expect(overdue.dueCents, 13440);

      final orders = await purchases.getPurchaseOrders();
      expect(orders.single.status, 'partially_received');

      // Idempotent.
      await seedPurchasesIfEmpty(db);
      expect(await purchases.getPurchases(), hasLength(all.length));
    });

    test('DemoDataService reset reseeds purchases deterministically', () async {
      final service = DemoDataService(db);
      await service.seedIfEmpty();
      final first = (await purchases.getPurchases()).length;
      await service.reset();
      expect((await purchases.getPurchases()).length, first);
    });
  });
}
