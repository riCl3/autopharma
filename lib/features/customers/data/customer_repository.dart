import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/customers/domain/customer_draft.dart';

/// Computed money position for one customer.
///
/// outstanding = opening + completed sales − POS paid − credit returns − customer payments.
/// Positive = customer owes us; negative = customer holds credit/advance.
class CustomerBalance {
  const CustomerBalance({
    required this.openingCents,
    required this.salesTotalCents,
    required this.posPaymentsCents,
    required this.creditReturnsCents,
    required this.paymentsReceivedCents,
    required this.billCount,
  });

  final int openingCents;
  final int salesTotalCents;
  final int posPaymentsCents;
  final int creditReturnsCents;
  final int paymentsReceivedCents;
  final int billCount;

  int get outstandingCents =>
      openingCents +
      salesTotalCents -
      posPaymentsCents -
      creditReturnsCents -
      paymentsReceivedCents;

  bool get isCredit => outstandingCents < 0;
  int get creditBalanceCents => isCredit ? -outstandingCents : 0;
}

/// One row of a customer ledger with running balance.
/// Positive [deltaCents] increases what the customer owes.
class CustomerLedgerEntry {
  const CustomerLedgerEntry({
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

/// Contract for customer data access.
abstract class CustomerRepository {
  Future<List<Customer>> getAll();
  Future<Customer?> getById(String id);
  Future<void> insert(Customer customer);
  Future<void> update(Customer customer);
  Future<void> delete(String id);

  Future<CustomerBalance> getBalance(String customerId);
  Future<List<Sale>> getSales(String customerId);
  Future<List<CustomerPayment>> getPayments(String customerId);
  Future<CustomerPayment> recordPayment(CustomerPayment payment);
  Future<List<CustomerLedgerEntry>> getLedger(String customerId);
}

/// Drift-backed implementation.
class CustomerRepositoryImpl implements CustomerRepository {
  final AppDatabase _db;
  final _uuid = const Uuid();

  CustomerRepositoryImpl(this._db);

  @override
  Future<List<Customer>> getAll() => (_db.select(
    _db.customers,
  )..orderBy([(c) => OrderingTerm.asc(c.name)])).get();

  @override
  Future<Customer?> getById(String id) => (_db.select(
    _db.customers,
  )..where((c) => c.id.equals(id))).getSingleOrNull();

  @override
  Future<void> insert(Customer customer) =>
      _db.into(_db.customers).insert(customer);

  @override
  Future<void> update(Customer customer) =>
      _db.update(_db.customers).replace(customer);

  @override
  Future<void> delete(String id) =>
      (_db.delete(_db.customers)..where((c) => c.id.equals(id))).go();

  @override
  Future<List<Sale>> getSales(String customerId) =>
      (_db.select(_db.sales)
            ..where((s) => s.customerId.equals(customerId))
            ..orderBy([(s) => OrderingTerm.desc(s.saleDate)]))
          .get();

  @override
  Future<List<CustomerPayment>> getPayments(String customerId) async {
    final rows = await (_db.select(
      _db.customerPayments,
    )..where((p) => p.customerId.equals(customerId))).get();
    rows.sort((a, b) => b.date.compareTo(a.date));
    return rows;
  }

  @override
  Future<CustomerBalance> getBalance(String customerId) async {
    final customer = await getById(customerId);
    if (customer == null) throw DatabaseException('Customer not found');

    final sales = await (_db.select(
      _db.sales,
    )..where((s) => s.customerId.equals(customerId))).get();
    final completedSales = sales.where((s) => s.status == 'completed').toList();
    final salesTotalCents = completedSales.fold<int>(
      0,
      (sum, s) => sum + s.totalCents,
    );
    final posPaymentsCents = completedSales.fold<int>(
      0,
      (sum, s) => sum + s.paidCents,
    );

    final returns = await (_db.select(
      _db.saleReturns,
    )..where((r) => r.customerId.equals(customerId))).get();
    final creditReturnsCents = returns
        .where((r) => r.refundMode == 'credit')
        .fold<int>(0, (sum, r) => sum + r.totalCents);

    final payments = await getPayments(customerId);
    final paymentsReceivedCents = payments.fold<int>(
      0,
      (sum, p) => sum + p.amountCents,
    );

    return CustomerBalance(
      openingCents: customer.openingBalanceCents,
      salesTotalCents: salesTotalCents,
      posPaymentsCents: posPaymentsCents,
      creditReturnsCents: creditReturnsCents,
      paymentsReceivedCents: paymentsReceivedCents,
      billCount: completedSales.length,
    );
  }

  @override
  Future<CustomerPayment> recordPayment(CustomerPayment payment) async {
    if (payment.amountCents <= 0) {
      throw ValidationException('Payment amount must be greater than zero');
    }
    if (!CustomerPaymentModes.all.contains(payment.mode)) {
      throw ValidationException('Select a valid payment mode');
    }
    final customer = await getById(payment.customerId);
    if (customer == null) throw DatabaseException('Customer not found');

    final saved = payment.id.isEmpty
        ? CustomerPayment(
            id: _uuid.v4(),
            customerId: payment.customerId,
            amountCents: payment.amountCents,
            mode: payment.mode,
            date: payment.date,
            reference: payment.reference,
            note: payment.note,
            createdAt: payment.createdAt,
          )
        : payment;
    await _db.into(_db.customerPayments).insert(saved);
    return saved;
  }

  @override
  Future<List<CustomerLedgerEntry>> getLedger(String customerId) async {
    final customer = await getById(customerId);
    if (customer == null) throw DatabaseException('Customer not found');

    final entries = <({DateTime date, int order, String label, int delta})>[];
    if (customer.openingBalanceCents != 0) {
      entries.add((
        date: customer.createdAt,
        order: 0,
        label: 'Opening balance',
        delta: customer.openingBalanceCents,
      ));
    }

    final sales = await (_db.select(
      _db.sales,
    )..where((s) => s.customerId.equals(customerId))).get();
    for (final sale in sales) {
      if (sale.status != 'completed') continue;
      final inv = sale.invoiceNo ?? sale.id.substring(0, 8);
      entries.add((
        date: sale.saleDate,
        order: 1,
        label: 'Invoice $inv',
        delta: sale.totalCents,
      ));
      if (sale.paidCents > 0) {
        entries.add((
          date: sale.saleDate,
          order: 2,
          label: 'Paid at billing ($inv)',
          delta: -sale.paidCents,
        ));
      }
    }

    final returns = await (_db.select(
      _db.saleReturns,
    )..where((r) => r.customerId.equals(customerId))).get();
    for (final ret in returns) {
      if (ret.refundMode != 'credit') continue;
      entries.add((
        date: ret.returnDate,
        order: 3,
        label: 'Credit note ${ret.docNumber}',
        delta: -ret.totalCents,
      ));
    }

    final payments = await getPayments(customerId);
    for (final payment in payments) {
      entries.add((
        date: payment.date,
        order: 4,
        label:
            'Payment (${CustomerPaymentModes.label(payment.mode)})'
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
        CustomerLedgerEntry(
          date: entry.date,
          label: entry.label,
          deltaCents: entry.delta,
          balanceCents: balance += entry.delta,
        ),
    ];
  }
}
