import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/customers/data/customer_repository.dart';
import 'package:autopharma/features/customers/domain/customer_draft.dart';

/// Business logic for customers, balances, payments and ledger.
class CustomerNotifier extends AsyncNotifier<List<Customer>> {
  CustomerRepository get _repo => ref.read(customerRepositoryProvider);
  final _uuid = const Uuid();

  @override
  Future<List<Customer>> build() async => _repo.getAll();

  Future<Customer> saveCustomer({
    required String id,
    required String name,
    String? phone,
    String? email,
    String? address,
    String? gstin,
    int openingBalanceCents = 0,
  }) async {
    validateCustomerFields(name: name, gstin: gstin, email: email);

    String? clean(String? v) =>
        v == null || v.trim().isEmpty ? null : v.trim();

    final existing = id.isEmpty ? null : await _repo.getById(id);
    if (id.isNotEmpty && existing == null) {
      throw ValidationException('Customer no longer exists');
    }

    final customer = Customer(
      id: id.isEmpty ? _uuid.v4() : id,
      name: name.trim(),
      phone: clean(phone),
      email: clean(email),
      address: clean(address),
      gstin: clean(gstin)?.toUpperCase(),
      openingBalanceCents: openingBalanceCents,
      createdAt: existing?.createdAt ?? DateTime.now(),
    );

    if (id.isEmpty) {
      await _repo.insert(customer);
    } else {
      await _repo.update(customer);
    }
    ref.invalidateSelf();
    return customer;
  }

  Future<void> deleteCustomer(String id) async {
    await _repo.delete(id);
    ref.invalidateSelf();
  }

  Future<CustomerBalance> getBalance(String customerId) =>
      _repo.getBalance(customerId);

  Future<List<Sale>> getSales(String customerId) => _repo.getSales(customerId);

  Future<List<CustomerPayment>> getPayments(String customerId) =>
      _repo.getPayments(customerId);

  Future<List<CustomerLedgerEntry>> getLedger(String customerId) =>
      _repo.getLedger(customerId);

  Future<CustomerPayment> recordPayment({
    required String customerId,
    required int amountCents,
    required String mode,
    DateTime? date,
    String? reference,
    String? note,
  }) async {
    final now = DateTime.now();
    final saved = await _repo.recordPayment(
      CustomerPayment(
        id: '',
        customerId: customerId,
        amountCents: amountCents,
        mode: mode,
        date: date ?? now,
        reference: reference,
        note: note,
        createdAt: now,
      ),
    );
    ref.invalidateSelf();
    return saved;
  }
}

final customerRepositoryProvider = Provider<CustomerRepository>((ref) {
  return CustomerRepositoryImpl(ref.watch(appDatabaseProvider));
});

final customerNotifierProvider =
    AsyncNotifierProvider<CustomerNotifier, List<Customer>>(
      CustomerNotifier.new,
    );
