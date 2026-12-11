import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/suppliers/data/supplier_repository.dart';
import 'package:autopharma/features/suppliers/data/suppliers_seed.dart';
import 'package:autopharma/features/suppliers/domain/supplier_draft.dart';

/// Business logic for suppliers: CRUD, balances, payments (plan S2/S5).
class SupplierNotifier extends AsyncNotifier<List<Supplier>> {
  SupplierRepository get _repo => ref.read(supplierRepositoryProvider);
  final _uuid = const Uuid();

  @override
  Future<List<Supplier>> build() async {
    await seedSuppliersIfEmpty(ref.read(appDatabaseProvider));
    return _repo.getAll();
  }

  Future<SupplierBalance> getBalance(String supplierId) =>
      _repo.getBalance(supplierId);

  Future<List<SupplierPayment>> getPayments(String supplierId) =>
      _repo.getPayments(supplierId);

  Future<List<SupplierLedgerEntry>> getLedger(String supplierId) =>
      _repo.getLedger(supplierId);

  /// Creates or updates a supplier from a validated draft.
  Future<Supplier> saveSupplier(SupplierDraft draft) async {
    validateSupplierDraft(draft);
    final now = DateTime.now();
    if (draft.isNew) {
      final supplier = draft.toSupplier(
        id: _uuid.v4(),
        createdAt: now,
        updatedAt: now,
      );
      final saved = await _repo.insert(supplier);
      ref.invalidateSelf();
      return saved;
    }
    final existing = await _repo.getById(draft.id);
    if (existing == null) {
      throw StateError('Supplier no longer exists');
    }
    final supplier = draft.toSupplier(
      id: draft.id,
      createdAt: existing.createdAt,
      updatedAt: now,
    );
    await _repo.update(supplier);
    ref.invalidateSelf();
    return supplier;
  }

  Future<void> setActive(String id, bool active) async {
    await _repo.setActive(id, active);
    ref.invalidateSelf();
  }

  Future<SupplierPayment> recordPayment({
    required String supplierId,
    required int amountCents,
    required String mode,
    required DateTime date,
    String? reference,
    String? note,
  }) async {
    final saved = await _repo.recordPayment(
      SupplierPayment(
        id: '',
        supplierId: supplierId,
        amountCents: amountCents,
        mode: mode,
        date: date,
        reference: reference,
        note: note,
        createdAt: DateTime.now(),
      ),
    );
    ref.invalidateSelf();
    return saved;
  }
}

final supplierRepositoryProvider = Provider<SupplierRepository>((ref) {
  return SupplierRepositoryImpl(ref.watch(appDatabaseProvider));
});

final supplierNotifierProvider =
    AsyncNotifierProvider<SupplierNotifier, List<Supplier>>(
      SupplierNotifier.new,
    );
