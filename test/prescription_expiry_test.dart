import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/expiry/data/expiry_repository.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/prescriptions/data/prescription_repository.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/purchases/data/purchases_seed.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';

void main() {
  late AppDatabase db;
  late PrescriptionRepositoryImpl prescriptions;
  late SaleRepositoryImpl sales;
  late ExpiryRepository expiryRepo;
  late PurchaseRepositoryImpl purchases;

  setUp(() async {
    db = AppDatabase.custom(NativeDatabase.memory());
    await seedInventoryIfEmpty(db);
    await seedPurchasesIfEmpty(db);
    prescriptions = PrescriptionRepositoryImpl(db);
    sales = SaleRepositoryImpl(db);
    purchases = PurchaseRepositoryImpl(db);
    expiryRepo = ExpiryRepository(db, InventoryRepositoryImpl(db));
  });

  tearDown(() => db.close());

  group('prescription records', () {
    test('creates Rx, verifies, searches by customer, and links to sale', () async {
      await db
          .into(db.customers)
          .insert(
            Customer(
              id: 'cust-rx',
              name: 'Ananya Sharma',
              phone: '9876501111',
              openingBalanceCents: 0,
              createdAt: DateTime(2026),
            ),
          );

      await expectLater(
        () => prescriptions.createPrescription(
          const CreatePrescriptionInput(patientName: '  '),
        ),
        throwsA(isA<ValidationException>()),
      );

      final rx = await prescriptions.createPrescription(
        CreatePrescriptionInput(
          customerId: 'cust-rx',
          patientName: 'Ananya Sharma',
          doctorName: 'Dr. Mehta',
          rxDate: DateTime(2026, 5, 10),
          notes: 'Take after meals',
        ),
      );
      expect(rx.rxNumber, startsWith('RX/'));
      expect(rx.verified, isFalse);

      await expectLater(
        () => prescriptions.verifyPrescription(rx.id, verifiedBy: '  '),
        throwsA(isA<ValidationException>()),
      );
      final verified = await prescriptions.verifyPrescription(
        rx.id,
        verifiedBy: 'R. Nair (RPh)',
      );
      expect(verified.verified, isTrue);
      expect(verified.verifiedBy, 'R. Nair (RPh)');

      final sale = await sales.createSale(
        CheckoutInput(
          customerId: 'cust-rx',
          prescriptionId: rx.id,
          items: const [
            SaleCheckoutItem(medicineId: 'med-amoxicillin', quantity: 2),
          ],
        ),
      );
      expect(sale.prescriptionId, rx.id);

      final linked = await prescriptions.getBySaleId(sale.id);
      expect(linked?.id, rx.id);
      expect(linked?.saleId, sale.id);

      final byCust = await prescriptions.getByCustomerId('cust-rx');
      expect(byCust, hasLength(1));

      final searchHit = await prescriptions.getAll(query: 'Mehta');
      expect(searchHit.single.id, rx.id);
    });
  });

  group('expiry management', () {
    test('classifies expired/30/60/90d batches and tracks supplier return eligibility', () async {
      final snapshot = await expiryRepo.getSnapshot();
      // Seeded inventory has AMX-001 expired, PAR-002 <=30d, IBU-001 <=60d,
      // OMP-001 & AMX-002 <=90d.
      expect(snapshot.expired.any((e) => e.batch.batchNumber == 'AMX-001'), isTrue);
      expect(snapshot.within30.any((e) => e.batch.batchNumber == 'PAR-002'), isTrue);
      expect(snapshot.within60.any((e) => e.batch.batchNumber == 'IBU-001'), isTrue);
      expect(snapshot.within90.any((e) => e.batch.batchNumber == 'AMX-002'), isTrue);

      // Seeded purchases bought AMX-002 (20 units) from PharmaLink -> return eligible!
      final amx2 = snapshot.entries.firstWhere(
        (e) => e.batch.batchNumber == 'AMX-002',
      );
      expect(amx2.isReturnEligible, isTrue);
      expect(amx2.returnOptions.first.supplierName, 'PharmaLink Agencies');
      expect(amx2.totalReturnableUnits, 20);

      // Returning all 20 purchased units removes return eligibility for that purchase line.
      final opt = amx2.returnOptions.first;
      await purchases.createPurchaseReturn(
        purchaseId: opt.purchaseId,
        lines: [
          PurchaseReturnLineInput(
            purchaseItemId: opt.purchaseItemId,
            quantity: 20,
          ),
        ],
        reason: 'Near expiry return',
      );
      final after = await expiryRepo.getSnapshot();
      final amx2After = after.entries.firstWhere(
        (e) => e.batch.batchNumber == 'AMX-002',
      );
      expect(amx2After.isReturnEligible, isFalse);
    });
  });
}
