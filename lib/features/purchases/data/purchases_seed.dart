import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/suppliers/data/suppliers_seed.dart';

/// Seeds demo purchases + one partially-received PO (plan P4-P9) on a
/// fresh install, by running the real purchase repository so batches,
/// movements and supplier payables are consistent. No-op once any
/// purchase exists.
Future<void> seedPurchasesIfEmpty(AppDatabase db) async {
  final existing = await db.select(db.purchases).get();
  if (existing.isNotEmpty) return;

  await seedSuppliersIfEmpty(db);
  final repo = PurchaseRepositoryImpl(db);
  final now = DateTime.now();

  // Fully paid purchase from MediServe (merges into PAR-001).
  await repo.createPurchase(
    CreatePurchaseInput(
      supplierId: 'sup-mediserve',
      invoiceNo: 'MS-2411',
      invoiceDate: now.subtract(const Duration(days: 10)),
      dueDate: now.add(const Duration(days: 20)),
      paidCents: 3360,
      paymentMode: 'bank',
      items: const [
        PurchaseItemInput(
          medicineId: 'med-paracetamol',
          batchNumber: 'PAR-001',
          quantity: 10,
          rateCents: 300,
          gstRate: 12,
        ),
      ],
    ),
  );

  // Overdue, unpaid purchase from PharmaLink.
  await repo.createPurchase(
    CreatePurchaseInput(
      supplierId: 'sup-pharmalink',
      invoiceNo: 'PL-9877',
      invoiceDate: now.subtract(const Duration(days: 40)),
      dueDate: now.subtract(const Duration(days: 10)),
      items: const [
        PurchaseItemInput(
          medicineId: 'med-amoxicillin',
          batchNumber: 'AMX-002',
          quantity: 20,
          rateCents: 600,
          gstRate: 12,
        ),
      ],
    ),
  );

  // Partially paid purchase from Sunrise.
  await repo.createPurchase(
    CreatePurchaseInput(
      supplierId: 'sup-sunrise',
      invoiceNo: 'SM-310',
      invoiceDate: now.subtract(const Duration(days: 5)),
      dueDate: now.add(const Duration(days: 5)),
      paidCents: 1000,
      paymentMode: 'upi',
      items: const [
        PurchaseItemInput(
          medicineId: 'med-metformin',
          batchNumber: 'MET-001',
          quantity: 20,
          rateCents: 180,
          gstRate: 5,
        ),
      ],
    ),
  );

  // Open PO from MediServe, partially received against OMP-001.
  final order = await repo.createPurchaseOrder(
    supplierId: 'sup-mediserve',
    expectedDate: now.add(const Duration(days: 7)),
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
  final orderItems = await repo.getPurchaseOrderItems(order.id);
  await repo.createPurchase(
    CreatePurchaseInput(
      supplierId: 'sup-mediserve',
      purchaseOrderId: order.id,
      invoiceDate: now.subtract(const Duration(days: 1)),
      items: [
        PurchaseItemInput(
          medicineId: 'med-omeprazole',
          batchNumber: 'OMP-001',
          quantity: 20,
          rateCents: 500,
          gstRate: 12,
          purchaseOrderItemId: orderItems.single.id,
        ),
      ],
    ),
  );
}
