import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/customers/customer_statement_pdf.dart';
import 'package:autopharma/features/customers/data/customer_repository.dart';
import 'package:autopharma/features/customers/domain/customer_draft.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late CustomerRepositoryImpl customers;
  late SaleRepositoryImpl sales;

  setUp(() async {
    db = AppDatabase.custom(NativeDatabase.memory());
    await seedInventoryIfEmpty(db);
    customers = CustomerRepositoryImpl(db);
    sales = SaleRepositoryImpl(db);
  });

  tearDown(() => db.close());

  group('customer balance & ledger', () {
    test(
      'outstanding reconciles opening, credit sales, credit returns and payments',
      () async {
        final now = DateTime(2026, 4, 1);
        await customers.insert(
          Customer(
            id: 'cust-1',
            name: 'Ramesh Verma',
            phone: '9876543210',
            gstin: '29ABCDE1234F1Z5',
            openingBalanceCents: 2000, // ₹20 opening due
            createdAt: now,
          ),
        );

        // Sale of ₹50 (10 × ₹5), ₹30 paid at counter -> ₹20 due.
        final sale1 = await sales.createSale(
          CheckoutInput(
            customerId: 'cust-1',
            date: DateTime(2026, 4, 2),
            items: const [
              SaleCheckoutItem(medicineId: 'med-paracetamol', quantity: 10),
            ],
            payments: const [SalePaymentInput(mode: 'cash', amountCents: 3000)],
          ),
        );
        final item1 = (await sales.getItems(sale1.id)).single;

        // Return 2 units (₹10) refunded on credit -> reduces due by ₹10.
        await sales.createSaleReturn(
          saleId: sale1.id,
          lines: [SaleReturnLineInput(saleItemId: item1.id, quantity: 2)],
          refundMode: 'credit',
          date: DateTime(2026, 4, 3),
        );

        // Return 1 unit (₹5) refunded in cash -> does NOT change credit balance.
        await sales.createSaleReturn(
          saleId: sale1.id,
          lines: [SaleReturnLineInput(saleItemId: item1.id, quantity: 1)],
          refundMode: 'cash',
          date: DateTime(2026, 4, 4),
        );

        // Cancelled sale should not affect balance.
        final cancelledSale = await sales.createSale(
          CheckoutInput(
            customerId: 'cust-1',
            date: DateTime(2026, 4, 5),
            items: const [
              SaleCheckoutItem(medicineId: 'med-paracetamol', quantity: 2),
            ],
          ),
        );
        await sales.cancelSale(cancelledSale.id);

        // Customer pays ₹15 towards account.
        await customers.recordPayment(
          CustomerPayment(
            id: '',
            customerId: 'cust-1',
            amountCents: 1500,
            mode: 'upi',
            date: DateTime(2026, 4, 6),
            createdAt: DateTime(2026, 4, 6),
          ),
        );

        // Net due: 2000 + 5000 - 3000 - 1000 - 1500 = 1500 (₹15).
        final balance = await customers.getBalance('cust-1');
        expect(balance.openingCents, 2000);
        expect(balance.salesTotalCents, 5000);
        expect(balance.posPaymentsCents, 3000);
        expect(balance.creditReturnsCents, 1000);
        expect(balance.paymentsReceivedCents, 1500);
        expect(balance.billCount, 1);
        expect(balance.outstandingCents, 1500);
        expect(balance.isCredit, isFalse);

        final ledger = await customers.getLedger('cust-1');
        expect(ledger.last.balanceCents, balance.outstandingCents);

        final pdf = await buildCustomerStatementPdf(
          customer: (await customers.getById('cust-1'))!,
          balance: balance,
          ledger: ledger,
        );
        expect(String.fromCharCodes(pdf.take(4)), '%PDF');
      },
    );

    test('overpayment creates customer credit balance', () async {
      await customers.insert(
        Customer(
          id: 'cust-adv',
          name: 'Meera Nair',
          openingBalanceCents: 500,
          createdAt: DateTime(2026, 4, 1),
        ),
      );
      await customers.recordPayment(
        CustomerPayment(
          id: '',
          customerId: 'cust-adv',
          amountCents: 2000,
          mode: 'cash',
          date: DateTime(2026, 4, 2),
          createdAt: DateTime(2026, 4, 2),
        ),
      );

      final balance = await customers.getBalance('cust-adv');
      expect(balance.outstandingCents, -1500);
      expect(balance.isCredit, isTrue);
      expect(balance.creditBalanceCents, 1500);
    });

    test('validation rejects bad payment inputs and invalid GSTIN', () async {
      await customers.insert(
        Customer(
          id: 'cust-val',
          name: 'Test',
          openingBalanceCents: 0,
          createdAt: DateTime(2026),
        ),
      );
      await expectLater(
        () => customers.recordPayment(
          CustomerPayment(
            id: '',
            customerId: 'cust-val',
            amountCents: 0,
            mode: 'cash',
            date: DateTime(2026),
            createdAt: DateTime(2026),
          ),
        ),
        throwsA(isA<ValidationException>()),
      );
      await expectLater(
        () => customers.recordPayment(
          CustomerPayment(
            id: '',
            customerId: 'cust-val',
            amountCents: 100,
            mode: 'crypto',
            date: DateTime(2026),
            createdAt: DateTime(2026),
          ),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => validateCustomerFields(name: 'A', gstin: 'BADGSTIN'),
        throwsA(isA<ValidationException>()),
      );
      validateCustomerFields(name: 'A', gstin: '29ABCDE1234F1Z5');
    });
  });
}
