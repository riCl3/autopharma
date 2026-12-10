import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/inventory/data/medicine_repository.dart';

/// Business logic for inventory: validation, stock rules, persistence.
///
/// No Flutter widgets are imported here — this is pure Dart.
class MedicineNotifier extends AsyncNotifier<List<Medicine>> {
  MedicineRepository get _repo => ref.read(medicineRepositoryProvider);
  final _uuid = const Uuid();

  @override
  Future<List<Medicine>> build() async => _repo.getAll();

  /// Creates or updates a medicine. Throws [ValidationException] on bad input.
  Future<void> saveMedicine({
    required String id,
    required String name,
    String? sku,
    required int priceCents,
    required int stock,
    int lowStockThreshold = 10,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ValidationException('Medicine name is required');
    if (priceCents < 0) throw ValidationException('Price cannot be negative');
    if (stock < 0) throw ValidationException('Stock cannot be negative');

    final now = DateTime.now();
    final medicine = Medicine(
      id: id,
      name: trimmed,
      sku: sku?.trim(),
      priceCents: priceCents,
      stock: stock,
      lowStockThreshold: lowStockThreshold,
      createdAt: now,
      updatedAt: now,
    );

    if (id.isEmpty) {
      _repo.insert(medicine.copyWith(id: _uuid.v4()));
    } else {
      _repo.update(medicine);
    }
    ref.invalidateSelf();
  }

  /// Deletes a medicine by id.
  Future<void> deleteMedicine(String id) async {
    _repo.delete(id);
    ref.invalidateSelf();
  }

  /// Decrements stock (used at checkout). Throws [ValidationException] if insufficient.
  Future<void> decrementStock(String medicineId, int quantity) async {
    _repo.decrementStock(medicineId, quantity);
    ref.invalidateSelf();
  }
}

/// Provides the repository impl.
final medicineRepositoryProvider = Provider<MedicineRepository>((ref) {
  return MedicineRepositoryImpl(ref.watch(appDatabaseProvider));
});

/// Provides the notifier.
final medicineNotifierProvider =
    AsyncNotifierProvider<MedicineNotifier, List<Medicine>>(MedicineNotifier.new);
