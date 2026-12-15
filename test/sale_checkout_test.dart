import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';
import 'package:autopharma/features/sales/invoice_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SaleRepositoryImpl sales;
  late InventoryRepositoryImpl inventory;

  setUp(() async {
    db = AppDatabase.custom(NativeDatabase.memory());
    await seedInventoryIfEmpty(db);
    sales = SaleRepositoryImpl(db);
    inventory = InventoryRepositoryImpl(db);
  });

  tearDown(() => db.close());

  group('checkout (SA3)', () {
    test(
      'FEFO success: GST split, split payments, movements, doc number',
      () async {
        final sale = await sales.createSale(
          CheckoutInput(
            items: const [
              SaleCheckoutItem(medicineId: 'med-amoxicillin', quantity: 30),
            ],
            payments: const [
              SalePaymentInput(mode: 'cash', amountCents: 20000),
              SalePaymentInput(mode: 'upi', amountCents: 5500),
            ],
          ),
        );
        expect(sale.invoiceNo, startsWith('INV/'));
        expect(sale.totalCents, 25500); // 30 × ₹8.50
        expect(sale.taxableCents, 22768);
        expect(sale.taxCents, 2732);
        expect(sale.taxableCents + sale.taxCents, sale.totalCents);
        expect(sale.paidCents, 25500);
        expect(sale.dueCents, 0);
        expect(sale.status, 'completed');

        final items = await sales.getItems(sale.id);
        expect(items, hasLength(1));
        // AMX-002 is the only usable batch (AMX-001 expired).
        expect(items.single.batchId, 'bat-amx-002');
        expect(items.single.costCents, 600);
        expect(items.single.medicineName, 'Amoxicillin');

        final payments = await sales.getPayments(sale.id);
        expect(payments.map((p) => p.mode), ['cash', 'upi']);

        final movements = await inventory.getBatchMovements('bat-amx-002');
        expect(
          movements.any(
            (m) => m.type == StockMovementTypes.sale && m.quantity == -30,
          ),
          isTrue,
        );
        final expiredMovements = await inventory.getBatchMovements(
          'bat-amx-001',
        );
        expect(
          expiredMovements.where((m) => m.type == StockMovementTypes.sale),
          isEmpty,
        );
      },
    );

    test('credit sale leaves a due balance', () async {
      final sale = await sales.createSale(
        CheckoutInput(
          items: const [
            SaleCheckoutItem(medicineId: 'med-paracetamol', quantity: 2),
          ],
          payments: const [SalePaymentInput(mode: 'cash', amountCents: 400)],
          customerId: 'cust-1',
        ),
      );
      expect(sale.totalCents, 1000);
      expect(sale.dueCents, 600);
    });

    test(
      'selected expired batch and insufficient stock are rejected',
      () async {
        await expectLater(
          () async => sales.createSale(
            CheckoutInput(
              items: const [
                SaleCheckoutItem(
                  medicineId: 'med-amoxicillin',
                  quantity: 1,
                  batchId: 'bat-amx-001',
                ),
              ],
            ),
          ),
          throwsA(isA<ValidationException>()),
        );
        await expectLater(
          () async => sales.createSale(
            CheckoutInput(
              items: const [
                SaleCheckoutItem(medicineId: 'med-amoxicillin', quantity: 41),
              ],
            ),
          ),
          throwsA(isA<ValidationException>()),
        );
      },
    );

    test('payments above the total are rejected', () async {
      await expectLater(
        () async => sales.createSale(
          CheckoutInput(
            items: const [
              SaleCheckoutItem(medicineId: 'med-paracetamol', quantity: 1),
            ],
            payments: const [
              SalePaymentInput(mode: 'cash', amountCents: 99999),
            ],
          ),
        ),
        throwsA(isA<ValidationException>()),
      );
    });

    test('line + cart discounts reconcile exactly', () async {
      final sale = await sales.createSale(
        CheckoutInput(
          items: const [
            SaleCheckoutItem(
              medicineId: 'med-paracetamol',
              quantity: 10,
              lineDiscountPercent: 10,
            ),
          ],
          cartDiscountPercent: 10,
          payments: const [SalePaymentInput(mode: 'upi', amountCents: 4050)],
        ),
      );
      // Gross 5000; line disc 500 → 4500; cart disc 450 → 4050.
      expect(sale.subtotalCents, 5000);
      expect(sale.discountCents, 950);
      expect(sale.totalCents, 4050);
      expect(sale.taxableCents + sale.taxCents, sale.totalCents);
    });

    test(
      'discount above cap blocked without override, allowed with it',
      () async {
        await expectLater(
          () async => sales.createSale(
            CheckoutInput(
              items: const [
                SaleCheckoutItem(medicineId: 'med-paracetamol', quantity: 1),
              ],
              cartDiscountPercent: 20,
            ),
          ),
          throwsA(isA<ValidationException>()),
        );
        final sale = await sales.createSale(
          CheckoutInput(
            items: const [
              SaleCheckoutItem(medicineId: 'med-paracetamol', quantity: 1),
            ],
            cartDiscountPercent: 20,
            discountOverride: true,
          ),
        );
        expect(sale.totalCents, 400);
      },
    );
  });

  group('cancel sale (SA7)', () {
    test(
      'restores batch stock and marks cancelled; second cancel blocked',
      () async {
        final sale = await sales.createSale(
          CheckoutInput(
            items: const [
              SaleCheckoutItem(medicineId: 'med-ibuprofen', quantity: 8),
            ],
            payments: const [SalePaymentInput(mode: 'cash', amountCents: 5200)],
          ),
        );
        await sales.cancelSale(sale.id, reason: 'Billing error');
        final saved = await sales.getById(sale.id);
        expect(saved?.status, 'cancelled');

        final batches = await inventory.getBatches();
        final ibu = batches.firstWhere((b) => b.id == 'bat-ibu-001');
        expect(ibu.quantity, 8);

        await expectLater(
          () async => sales.cancelSale(sale.id),
          throwsA(isA<ValidationException>()),
        );
      },
    );
  });

  group('sale returns (SA8)', () {
    test('partial return with restock credits and restores stock', () async {
      final sale = await sales.createSale(
        CheckoutInput(
          items: const [
            SaleCheckoutItem(medicineId: 'med-paracetamol', quantity: 10),
          ],
          payments: const [SalePaymentInput(mode: 'cash', amountCents: 5000)],
        ),
      );
      final item = (await sales.getItems(sale.id)).single;
      final created = await sales.createSaleReturn(
        saleId: sale.id,
        lines: [SaleReturnLineInput(saleItemId: item.id, quantity: 4)],
        reason: 'Sealed strip returned',
      );
      expect(created.docNumber, startsWith('SR/'));
      expect(created.totalCents, 2000);

      final returnable = await sales.getReturnableItems(sale.id);
      expect(returnable.single.remaining, 6);

      await expectLater(
        () async => sales.createSaleReturn(
          saleId: sale.id,
          lines: [SaleReturnLineInput(saleItemId: item.id, quantity: 7)],
        ),
        throwsA(isA<ValidationException>()),
      );
    });

    test(
      'restock of an expired batch is blocked; no-restock return works',
      () async {
        // Sell Metformin? Need an expired batch sale: create one via purchase
        // logic is heavy — instead use amoxicillin FEFO from healthy batch,
        // then manually expire its batch date in the DB.
        final sale = await sales.createSale(
          CheckoutInput(
            items: const [
              SaleCheckoutItem(medicineId: 'med-amoxicillin', quantity: 2),
            ],
          ),
        );
        final item = (await sales.getItems(sale.id)).single;
        await db.customStatement(
          "UPDATE inventory_batch SET expiry_date = ${DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000} WHERE id = 'bat-amx-002'",
        );
        await expectLater(
          () async => sales.createSaleReturn(
            saleId: sale.id,
            lines: [SaleReturnLineInput(saleItemId: item.id, quantity: 1)],
          ),
          throwsA(isA<ValidationException>()),
        );
        final created = await sales.createSaleReturn(
          saleId: sale.id,
          lines: [SaleReturnLineInput(saleItemId: item.id, quantity: 1)],
          restock: false,
          reason: 'Expired on return',
        );
        expect(created.totalCents, 850);
      },
    );
  });

  group('held bills (SA9)', () {
    test('save, list, delete round-trip with JSON encode/decode', () async {
      final json = SaleRepositoryImpl.encodeCartJson([
        {
          'medicineId': 'med-paracetamol',
          'quantity': 3,
          'batchId': null,
          'discountPercent': 5,
          'unitPriceCents': 500,
        },
      ]);
      final bill = await sales.saveHeldBill(
        label: 'Counter 1',
        cartJson: json,
        discountPercent: 5,
      );
      expect(await sales.getHeldBills(), hasLength(1));
      final decoded = SaleRepositoryImpl.decodeCartJson(bill.cartJson);
      expect(decoded.single['medicineId'], 'med-paracetamol');
      expect(decoded.single['quantity'], 3);

      await sales.deleteHeldBill(bill.id);
      expect(await sales.getHeldBills(), isEmpty);
    });
  });

  group('invoice PDF (SA6)', () {
    test('amount in words uses Indian numbering', () {
      expect(amountInWords(0), 'Zero Rupees Only');
      expect(
        amountInWords(123456),
        'One Thousand Two Hundred Thirty Four Rupees and Fifty Six Paise Only',
      );
      expect(amountInWords(10000000), 'One Lakh Rupees Only');
    });

    test('builds A4 and thermal PDFs', () async {
      final sale = await sales.createSale(
        CheckoutInput(
          items: const [
            SaleCheckoutItem(medicineId: 'med-paracetamol', quantity: 2),
          ],
          payments: const [SalePaymentInput(mode: 'cash', amountCents: 1000)],
        ),
      );
      final items = await sales.getItems(sale.id);
      final payments = await sales.getPayments(sale.id);
      for (final thermal in <double?>[null, 80]) {
        final bytes = await buildInvoicePdf(
          sale: sale,
          items: items,
          payments: payments,
          thermalWidthMm: thermal,
        );
        expect(String.fromCharCodes(bytes.take(4)), '%PDF');
        expect(bytes.length, greaterThan(1000));
      }
    });
  });
}
