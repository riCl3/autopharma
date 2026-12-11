import 'package:autopharma/core/database/app_database.dart';

/// Seeds three demo suppliers on a fresh install (plan S6). One sits over
/// its credit limit so the list/profile alerts are visible immediately.
/// Skipped when any supplier already exists.
Future<void> seedSuppliersIfEmpty(AppDatabase db) async {
  final existing = await db.select(db.suppliers).get();
  if (existing.isNotEmpty) return;

  final now = DateTime.now();
  final created = now.subtract(const Duration(days: 120));

  final suppliers = <Supplier>[
    Supplier(
      id: 'sup-mediserve',
      name: 'MediServe Distributors',
      contactPerson: 'Rajesh Kumar',
      phone: '9876500001',
      email: 'orders@mediserve.in',
      address: 'Plot 14, MIDC Industrial Area, Pune 411019',
      gstin: '27AAKCM1234F1Z5',
      creditLimitCents: 500000, // ₹5,000
      paymentTermsDays: 30,
      openingBalanceCents: 125000, // ₹1,250 owed
      isActive: true,
      createdAt: created,
      updatedAt: created,
    ),
    Supplier(
      id: 'sup-pharmalink',
      name: 'PharmaLink Agencies',
      contactPerson: 'Sunita Verma',
      phone: '9812000002',
      email: 'sales@pharmalink.co.in',
      address: '42 MG Road, Bengaluru 560001',
      gstin: '29AAECP5678G2Z9',
      creditLimitCents: 100000, // ₹1,000 — deliberately exceeded below
      paymentTermsDays: 15,
      openingBalanceCents: 250000, // ₹2,500 owed → over credit limit
      isActive: true,
      createdAt: created,
      updatedAt: created,
    ),
    Supplier(
      id: 'sup-sunrise',
      name: 'Sunrise Med Supply',
      contactPerson: 'Amit Patel',
      phone: '9900100003',
      email: null,
      address: 'Sector 62, Noida 201309',
      gstin: null,
      creditLimitCents: null,
      paymentTermsDays: 45,
      openingBalanceCents: 50000, // ₹500 owed, ₹200 already paid
      isActive: true,
      createdAt: created,
      updatedAt: created,
    ),
  ];

  final payments = <SupplierPayment>[
    SupplierPayment(
      id: 'suppay-sunrise-001',
      supplierId: 'sup-sunrise',
      amountCents: 20000,
      mode: 'upi',
      date: now.subtract(const Duration(days: 20)),
      reference: 'UTR882310045',
      note: 'Part payment',
      createdAt: now.subtract(const Duration(days: 20)),
    ),
  ];

  await db.transaction(() async {
    await db.batch((b) {
      b.insertAll(db.suppliers, suppliers);
      b.insertAll(db.supplierPayments, payments);
    });
  });
}
