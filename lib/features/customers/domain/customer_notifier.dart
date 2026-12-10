import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/customers/data/customer_repository.dart';

/// Business logic for customers.
class CustomerNotifier extends AsyncNotifier<List<Customer>> {
  CustomerRepository get _repo => ref.read(customerRepositoryProvider);
  final _uuid = const Uuid();

  @override
  Future<List<Customer>> build() async => _repo.getAll();

  Future<void> saveCustomer({
    required String id,
    required String name,
    String? phone,
    String? email,
    String? address,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ValidationException('Customer name is required');

    final now = DateTime.now();
    final customer = Customer(
      id: id,
      name: trimmed,
      phone: phone?.trim(),
      email: email?.trim(),
      address: address?.trim(),
      createdAt: now,
    );

    if (id.isEmpty) {
      _repo.insert(customer.copyWith(id: _uuid.v4()));
    } else {
      _repo.update(customer);
    }
    ref.invalidateSelf();
  }

  Future<void> deleteCustomer(String id) async {
    _repo.delete(id);
    ref.invalidateSelf();
  }
}

final customerRepositoryProvider = Provider<CustomerRepository>((ref) {
  return CustomerRepositoryImpl(ref.watch(appDatabaseProvider));
});

final customerNotifierProvider =
    AsyncNotifierProvider<CustomerNotifier, List<Customer>>(CustomerNotifier.new);
