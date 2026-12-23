import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/prescriptions/data/prescription_repository.dart';

class PrescriptionNotifier extends AsyncNotifier<List<Prescription>> {
  PrescriptionRepository get _repo => ref.read(prescriptionRepositoryProvider);

  @override
  Future<List<Prescription>> build() => _repo.getAll();

  Future<Prescription> createPrescription(
    CreatePrescriptionInput input,
  ) async {
    final created = await _repo.createPrescription(input);
    ref.invalidateSelf();
    return created;
  }

  Future<void> attachToSale(String prescriptionId, String saleId) async {
    await _repo.attachToSale(prescriptionId, saleId);
    ref.invalidateSelf();
  }

  Future<Prescription> verifyPrescription(
    String id, {
    required String verifiedBy,
  }) async {
    final updated = await _repo.verifyPrescription(id, verifiedBy: verifiedBy);
    ref.invalidateSelf();
    return updated;
  }

  Future<void> setAttachmentPath(String id, String? path) async {
    await _repo.setAttachmentPath(id, path);
    ref.invalidateSelf();
  }
}

final prescriptionRepositoryProvider = Provider<PrescriptionRepository>((ref) {
  return PrescriptionRepositoryImpl(ref.watch(appDatabaseProvider));
});

final prescriptionNotifierProvider =
    AsyncNotifierProvider<PrescriptionNotifier, List<Prescription>>(
      PrescriptionNotifier.new,
    );
