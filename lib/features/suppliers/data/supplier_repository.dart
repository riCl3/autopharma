import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/suppliers/domain/supplier_draft.dart';

/// Computed money position for one supplier (plan S2/S4).
///
/// outstanding = opening + purchases − payments − purchase returns.
/// Purchases/returns tables arrive in P4, so those components are 0 until
/// then; the formula already accounts for them.
class SupplierBalance {
  const SupplierBalance({
    required this.openingCents,
    required this.purchasesCents,
    required this.paymentsCents,
    required this.returnsCents,
    required this.creditLimitCents,
  });

  final int openingCents;
  final int purchasesCents;
  final int paymentsCents;
  final int returnsCents;
  final int? creditLimitCents;

  /// Positive = we owe the supplier. Negative = advance held by them.
  int get outstandingCents =>
      openingCents + purchasesCents - paymentsCents - returnsCents;

  bool get isAdvance => outstandingCents < 0;

  bool get isOverCreditLimit =>
      creditLimitCents != null && outstandingCents > creditLimitCents!;

  /// Remaining credit before the limit; null when no limit configured.
  int? get availableCreditCents =>
      creditLimitCents == null ? null : creditLimitCents! - outstandingCents;
}

/// One row of a supplier ledger: a dated money movement with running
/// balance (plan S4). Positive delta increases what we owe.
class SupplierLedgerEntry {
  const SupplierLedgerEntry({
    required this.date,
    required this.label,
    required this.deltaCents,
    required this.balanceCents,
  });

  final DateTime date;
  final String label;
  final int deltaCents;
  final int balanceCents;
}

/// Contract for supplier data access.
abstract class SupplierRepository {
  Future<List<Supplier>> getAll({bool includeInactive = true});
  Future<Supplier?> getById(String id);
  Future<Supplier> insert(Supplier supplier);
  Future<void> update(Supplier supplier);
  Future<void> setActive(String id, bool active);

  /// Duplicate guards (plan S2): case-insensitive GSTIN, exact phone.
  Future<bool> gstinExists(String gstin, {String? excludeId});
  Future<bool> phoneExists(String phone, {String? excludeId});

  Future<SupplierBalance> getBalance(String supplierId);
  Future<List<SupplierPayment>> getPayments(String supplierId);
  Future<SupplierPayment> recordPayment(SupplierPayment payment);

  /// Chronological ledger with running balance; final balance equals
  /// [SupplierBalance.outstandingCents] for the same supplier (plan S4).
  Future<List<SupplierLedgerEntry>> getLedger(String supplierId);
}

/// Drift-backed implementation.
class SupplierRepositoryImpl implements SupplierRepository {
  SupplierRepositoryImpl(this._db);

  final AppDatabase _db;
  final _uuid = const Uuid();

  @override
  Future<List<Supplier>> getAll({bool includeInactive = true}) async {
    final query = _db.select(_db.suppliers);
    if (!includeInactive) {
      query.where((s) => s.isActive.equals(true));
    }
    query.orderBy([(s) => OrderingTerm.asc(s.name)]);
    return query.get();
  }

  @override
  Future<Supplier?> getById(String id) => (_db.select(
    _db.suppliers,
  )..where((s) => s.id.equals(id))).getSingleOrNull();

  Future<void> _assertNoDuplicates(Supplier supplier) async {
    final gstin = supplier.gstin?.toUpperCase();
    if (gstin != null && gstin.isNotEmpty) {
      if (await gstinExists(gstin, excludeId: supplier.id)) {
        throw ValidationException('Another supplier already uses GSTIN $gstin');
      }
    }
    final phone = supplier.phone;
    if (phone != null && phone.trim().isNotEmpty) {
      if (await phoneExists(phone.trim(), excludeId: supplier.id)) {
        throw ValidationException(
          'Another supplier already uses phone ${phone.trim()}',
        );
      }
    }
  }

  @override
  Future<Supplier> insert(Supplier supplier) async {
    await _assertNoDuplicates(supplier);
    await _db.into(_db.suppliers).insert(supplier);
    return supplier;
  }

  @override
  Future<void> update(Supplier supplier) async {
    await _assertNoDuplicates(supplier);
    await _db
        .update(_db.suppliers)
        .replace(supplier.copyWith(updatedAt: DateTime.now()));
  }

  @override
  Future<void> setActive(String id, bool active) async {
    await (_db.update(_db.suppliers)..where((s) => s.id.equals(id))).write(
      SuppliersCompanion(
        isActive: Value(active),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<bool> gstinExists(String gstin, {String? excludeId}) async {
    final normalized = gstin.trim().toUpperCase();
    if (normalized.isEmpty) return false;
    final rows = await (_db.select(
      _db.suppliers,
    )..where((s) => s.gstin.upper().equals(normalized))).get();
    return rows.any((s) => s.id != excludeId);
  }

  @override
  Future<bool> phoneExists(String phone, {String? excludeId}) async {
    final normalized = phone.trim();
    if (normalized.isEmpty) return false;
    final rows = await (_db.select(
      _db.suppliers,
    )..where((s) => s.phone.equals(normalized))).get();
    return rows.any((s) => s.id != excludeId);
  }

  @override
  Future<SupplierBalance> getBalance(String supplierId) async {
    final supplier = await getById(supplierId);
    if (supplier == null) throw DatabaseException('Supplier not found');
    final payments = await getPayments(supplierId);
    final paymentsCents = payments.fold<int>(
      0,
      (sum, p) => sum + p.amountCents,
    );
    final purchases = await (_db.select(
      _db.purchases,
    )..where((p) => p.supplierId.equals(supplierId))).get();
    final purchasesCents = purchases.fold<int>(
      0,
      (sum, p) => sum + p.totalCents,
    );
    final returns = await (_db.select(
      _db.purchaseReturns,
    )..where((r) => r.supplierId.equals(supplierId))).get();
    final returnsCents = returns.fold<int>(0, (sum, r) => sum + r.totalCents);
    return SupplierBalance(
      openingCents: supplier.openingBalanceCents,
      purchasesCents: purchasesCents,
      paymentsCents: paymentsCents,
      returnsCents: returnsCents,
      creditLimitCents: supplier.creditLimitCents,
    );
  }

  @override
  Future<List<SupplierPayment>> getPayments(String supplierId) async {
    final rows = await (_db.select(
      _db.supplierPayments,
    )..where((p) => p.supplierId.equals(supplierId))).get();
    rows.sort((a, b) => b.date.compareTo(a.date));
    return rows;
  }

  @override
  Future<SupplierPayment> recordPayment(SupplierPayment payment) async {
    if (payment.amountCents <= 0) {
      throw ValidationException('Payment amount must be greater than zero');
    }
    if (!SupplierPaymentModes.all.contains(payment.mode)) {
      throw ValidationException('Select a valid payment mode');
    }
    final supplier = await getById(payment.supplierId);
    if (supplier == null) throw DatabaseException('Supplier not found');
    // Overpayment creates an advance; the UI confirms first (plan S5).
    final saved = payment.id.isEmpty
        ? SupplierPayment(
            id: _uuid.v4(),
            supplierId: payment.supplierId,
            amountCents: payment.amountCents,
            mode: payment.mode,
            date: payment.date,
            reference: payment.reference,
            note: payment.note,
            createdAt: payment.createdAt,
          )
        : payment;
    await _db.into(_db.supplierPayments).insert(saved);
    return saved;
  }

  @override
  Future<List<SupplierLedgerEntry>> getLedger(String supplierId) async {
    final supplier = await getById(supplierId);
    if (supplier == null) throw DatabaseException('Supplier not found');
    final payments = await getPayments(supplierId);
    final purchases = await (_db.select(
      _db.purchases,
    )..where((p) => p.supplierId.equals(supplierId))).get();
    final returns = await (_db.select(
      _db.purchaseReturns,
    )..where((r) => r.supplierId.equals(supplierId))).get();

    final entries = <({DateTime date, int order, String label, int delta})>[];
    if (supplier.openingBalanceCents != 0) {
      entries.add((
        date: supplier.createdAt,
        order: 0,
        label: 'Opening balance',
        delta: supplier.openingBalanceCents,
      ));
    }
    for (final purchase in purchases) {
      entries.add((
        date: purchase.invoiceDate,
        order: 1,
        label:
            'Purchase ${purchase.docNumber}'
            '${purchase.invoiceNo != null ? ' (${purchase.invoiceNo})' : ''}',
        delta: purchase.totalCents,
      ));
    }
    for (final ret in returns) {
      entries.add((
        date: ret.returnDate,
        order: 2,
        label: 'Purchase return ${ret.docNumber}',
        delta: -ret.totalCents,
      ));
    }
    for (final payment in payments) {
      entries.add((
        date: payment.date,
        order: 3,
        label:
            'Payment (${SupplierPaymentModes.label(payment.mode)})'
            '${payment.reference != null ? ' · ${payment.reference}' : ''}',
        delta: -payment.amountCents,
      ));
    }
    entries.sort((a, b) {
      final cmp = a.date.compareTo(b.date);
      return cmp != 0 ? cmp : a.order.compareTo(b.order);
    });

    var balance = 0;
    return [
      for (final entry in entries)
        SupplierLedgerEntry(
          date: entry.date,
          label: entry.label,
          deltaCents: entry.delta,
          balanceCents: balance += entry.delta,
        ),
    ];
  }
}
