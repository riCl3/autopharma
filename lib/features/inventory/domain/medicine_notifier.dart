import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/inventory/data/medicine_repository.dart';
import 'package:autopharma/features/inventory/domain/medicine_draft.dart';

/// Business logic for the medicine master: validation and persistence.
///
/// No Flutter widgets are imported here — this is pure Dart.
class MedicineNotifier extends AsyncNotifier<List<Medicine>> {
  MedicineRepository get _repo => ref.read(medicineRepositoryProvider);
  final _uuid = const Uuid();

  @override
  Future<List<Medicine>> build() => _repo.getAll();

  /// Creates or updates a medicine. Throws [ValidationException] on bad input.
  Future<void> saveMedicine(MedicineDraft draft) async {
    validateMedicineDraft(draft);

    final barcode = draft.normalizedBarcode;
    if (barcode != null &&
        await _repo.barcodeExists(
          barcode,
          excludeId: draft.isNew ? null : draft.id,
        )) {
      throw ValidationException('Barcode is already used by another medicine');
    }

    final isNew = draft.isNew;
    final existing = isNew ? null : await _repo.getById(draft.id);
    if (!isNew && existing == null) {
      throw ValidationException('Medicine no longer exists');
    }

    final id = isNew ? _uuid.v4() : draft.id;
    final now = DateTime.now();
    final medicine = draft.toMedicine(
      id: id,
      stock: existing?.stock ?? draft.openingStock,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    if (isNew) {
      await _repo.insert(medicine);
    } else {
      await _repo.update(medicine);
    }
    ref.invalidateSelf();
  }

  /// Deactivates a medicine: it disappears from billing/inventory pickers but
  /// its history and stock records are preserved.
  Future<void> deactivate(String id) async {
    await _repo.setActive(id, false);
    ref.invalidateSelf();
  }

  Future<void> reactivate(String id) async {
    await _repo.setActive(id, true);
    ref.invalidateSelf();
  }

  /// Deletes a medicine by id. Prefer [deactivate] once sales exist.
  Future<void> deleteMedicine(String id) async {
    await _repo.delete(id);
    ref.invalidateSelf();
  }

  /// Decrements stock (used at checkout). Throws [ValidationException] if
  /// insufficient usable stock.
  Future<void> decrementStock(String medicineId, int quantity) async {
    await _repo.decrementStock(medicineId, quantity);
    ref.invalidateSelf();
  }
}

/// Provides the repository impl.
final medicineRepositoryProvider = Provider<MedicineRepository>((ref) {
  return MedicineRepositoryImpl(ref.watch(appDatabaseProvider));
});

/// Provides the notifier.
final medicineNotifierProvider =
    AsyncNotifierProvider<MedicineNotifier, List<Medicine>>(
      MedicineNotifier.new,
    );
