import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/data/document_number_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';

class CreatePrescriptionInput {
  const CreatePrescriptionInput({
    required this.patientName,
    this.customerId,
    this.doctorName,
    this.rxDate,
    this.saleId,
    this.attachmentPath,
    this.notes,
    this.verified = false,
    this.verifiedBy,
  });

  final String? customerId;
  final String patientName;
  final String? doctorName;
  final DateTime? rxDate;
  final String? saleId;
  final String? attachmentPath;
  final String? notes;
  final bool verified;
  final String? verifiedBy;
}

/// Contract for prescription records (§8).
abstract class PrescriptionRepository {
  Future<List<Prescription>> getAll({
    String? query,
    String? customerId,
    bool? verifiedOnly,
  });
  Future<Prescription?> getById(String id);
  Future<Prescription?> getBySaleId(String saleId);
  Future<List<Prescription>> getByCustomerId(String customerId);
  Future<Prescription> createPrescription(CreatePrescriptionInput input);
  Future<void> attachToSale(String prescriptionId, String saleId);
  Future<Prescription> verifyPrescription(
    String id, {
    required String verifiedBy,
  });
  Future<void> setAttachmentPath(String id, String? path);
}

class PrescriptionRepositoryImpl implements PrescriptionRepository {
  PrescriptionRepositoryImpl(this._db);

  final AppDatabase _db;
  final _uuid = const Uuid();
  late final _docNumbers = DocumentNumberService(_db);

  @override
  Future<List<Prescription>> getAll({
    String? query,
    String? customerId,
    bool? verifiedOnly,
  }) async {
    final q = _db.select(_db.prescriptions)
      ..orderBy([(p) => OrderingTerm.desc(p.rxDate)]);
    if (customerId != null) {
      q.where((p) => p.customerId.equals(customerId));
    }
    if (verifiedOnly != null) {
      q.where((p) => p.verified.equals(verifiedOnly));
    }
    var rows = await q.get();
    final needle = query?.trim().toLowerCase();
    if (needle != null && needle.isNotEmpty) {
      rows = rows.where((p) {
        return p.rxNumber.toLowerCase().contains(needle) ||
            p.patientName.toLowerCase().contains(needle) ||
            (p.doctorName?.toLowerCase().contains(needle) ?? false);
      }).toList();
    }
    return rows;
  }

  @override
  Future<Prescription?> getById(String id) => (_db.select(
    _db.prescriptions,
  )..where((p) => p.id.equals(id))).getSingleOrNull();

  @override
  Future<Prescription?> getBySaleId(String saleId) async {
    final bySale = await (_db.select(
      _db.prescriptions,
    )..where((p) => p.saleId.equals(saleId))).getSingleOrNull();
    if (bySale != null) return bySale;
    final sale = await (_db.select(
      _db.sales,
    )..where((s) => s.id.equals(saleId))).getSingleOrNull();
    if (sale?.prescriptionId != null) {
      return getById(sale!.prescriptionId!);
    }
    return null;
  }

  @override
  Future<List<Prescription>> getByCustomerId(String customerId) =>
      getAll(customerId: customerId);

  @override
  Future<Prescription> createPrescription(CreatePrescriptionInput input) async {
    final patient = input.patientName.trim();
    if (patient.isEmpty) {
      throw ValidationException('Patient name is required');
    }
    final verifier = input.verifiedBy?.trim();
    if (input.verified && (verifier == null || verifier.isEmpty)) {
      throw ValidationException(
        'Enter pharmacist name/initials to mark as verified',
      );
    }

    final rxDate = input.rxDate ?? DateTime.now();
    final rxNumber = await _docNumbers.nextDocumentNumber(
      docType: DocTypes.prescription,
      date: rxDate,
    );
    final id = _uuid.v4();
    final now = DateTime.now();

    String? clean(String? v) =>
        v == null || v.trim().isEmpty ? null : v.trim();

    final record = Prescription(
      id: id,
      rxNumber: rxNumber,
      customerId: input.customerId,
      patientName: patient,
      doctorName: clean(input.doctorName),
      rxDate: rxDate,
      saleId: input.saleId,
      attachmentPath: clean(input.attachmentPath),
      notes: clean(input.notes),
      verified: input.verified,
      verifiedBy: input.verified ? verifier : null,
      verifiedAt: input.verified ? now : null,
      createdAt: now,
    );

    await _db.transaction(() async {
      await _db.into(_db.prescriptions).insert(record);
      if (input.saleId != null) {
        await (_db.update(
          _db.sales,
        )..where((s) => s.id.equals(input.saleId!))).write(
          SalesCompanion(prescriptionId: Value(id)),
        );
      }
    });
    return record;
  }

  @override
  Future<void> attachToSale(String prescriptionId, String saleId) {
    return _db.transaction(() async {
      final rx = await getById(prescriptionId);
      if (rx == null) throw DatabaseException('Prescription not found');
      await (_db.update(_db.sales)..where((s) => s.id.equals(saleId))).write(
        SalesCompanion(prescriptionId: Value(prescriptionId)),
      );
      if (rx.saleId == null) {
        await (_db.update(_db.prescriptions)
              ..where((p) => p.id.equals(prescriptionId)))
            .write(PrescriptionsCompanion(saleId: Value(saleId)));
      }
    });
  }

  @override
  Future<Prescription> verifyPrescription(
    String id, {
    required String verifiedBy,
  }) async {
    final verifier = verifiedBy.trim();
    if (verifier.isEmpty) {
      throw ValidationException('Enter pharmacist name or initials');
    }
    final existing = await getById(id);
    if (existing == null) throw DatabaseException('Prescription not found');
    final now = DateTime.now();
    await (_db.update(
      _db.prescriptions,
    )..where((p) => p.id.equals(id))).write(
      PrescriptionsCompanion(
        verified: const Value(true),
        verifiedBy: Value(verifier),
        verifiedAt: Value(now),
      ),
    );
    return (await getById(id))!;
  }

  @override
  Future<void> setAttachmentPath(String id, String? path) async {
    await (_db.update(
      _db.prescriptions,
    )..where((p) => p.id.equals(id))).write(
      PrescriptionsCompanion(attachmentPath: Value(path)),
    );
  }
}
