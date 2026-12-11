import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';

/// Business logic for purchases (plan P4): list state plus pass-throughs
/// for entry, payments, returns and orders.
class PurchaseNotifier extends AsyncNotifier<List<Purchase>> {
  PurchaseRepository get _repo => ref.read(purchaseRepositoryProvider);

  @override
  Future<List<Purchase>> build() => _repo.getPurchases();

  Future<Purchase> createPurchase(CreatePurchaseInput input) async {
    final purchase = await _repo.createPurchase(input);
    ref.invalidateSelf();
    return purchase;
  }

  Future<void> recordPurchasePayment({
    required String purchaseId,
    required int amountCents,
    required String mode,
    DateTime? date,
    String? reference,
    String? note,
  }) async {
    await _repo.recordPurchasePayment(
      purchaseId: purchaseId,
      amountCents: amountCents,
      mode: mode,
      date: date,
      reference: reference,
      note: note,
    );
    ref.invalidateSelf();
  }

  Future<PurchaseReturn> createPurchaseReturn({
    required String purchaseId,
    required List<PurchaseReturnLineInput> lines,
    String? reason,
    DateTime? date,
    String? notes,
  }) async {
    final created = await _repo.createPurchaseReturn(
      purchaseId: purchaseId,
      lines: lines,
      reason: reason,
      date: date,
      notes: notes,
    );
    ref.invalidateSelf();
    return created;
  }

  Future<List<PendingPurchase>> getPendingPurchases() =>
      _repo.getPendingPurchases();

  Future<PurchaseOrder> createPurchaseOrder({
    required String supplierId,
    required List<PurchaseItemInput> items,
    DateTime? expectedDate,
    String? notes,
  }) => _repo.createPurchaseOrder(
    supplierId: supplierId,
    items: items,
    expectedDate: expectedDate,
    notes: notes,
  );

  Future<List<PurchaseOrder>> getPurchaseOrders() => _repo.getPurchaseOrders();

  Future<List<PurchaseOrderItem>> getPurchaseOrderItems(String orderId) =>
      _repo.getPurchaseOrderItems(orderId);
}

final purchaseRepositoryProvider = Provider<PurchaseRepository>((ref) {
  return PurchaseRepositoryImpl(ref.watch(appDatabaseProvider));
});

final purchaseNotifierProvider =
    AsyncNotifierProvider<PurchaseNotifier, List<Purchase>>(
      PurchaseNotifier.new,
    );
