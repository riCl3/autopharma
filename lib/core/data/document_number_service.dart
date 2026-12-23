import 'package:drift/drift.dart';

import 'package:autopharma/core/database/app_database.dart';

/// Logical document kinds with their default prefixes (plan A2/F3).
abstract final class DocTypes {
  static const String sale = 'sale';
  static const String purchase = 'purchase';
  static const String saleReturn = 'saleReturn';
  static const String purchaseReturn = 'purchaseReturn';
  static const String purchaseOrder = 'purchaseOrder';
  static const String prescription = 'prescription';

  static const Map<String, String> defaultPrefixes = {
    sale: 'INV',
    purchase: 'PUR',
    saleReturn: 'SR',
    purchaseReturn: 'PR',
    purchaseOrder: 'PO',
    prescription: 'RX',
  };
}

/// Issues per-type, per-financial-year document numbers (plan F3).
///
/// Numbers look like `INV/2026-27/0001`. Allocation happens inside a
/// database transaction, so concurrent callers can never receive the
/// same number.
class DocumentNumberService {
  DocumentNumberService(this._db);

  final AppDatabase _db;

  /// Indian financial-year label for [date] (1 Apr – 31 Mar), e.g. `2026-27`.
  static String financialYearFor(DateTime date) {
    final startYear = date.month >= 4 ? date.year : date.year - 1;
    final endShort = ((startYear + 1) % 100).toString().padLeft(2, '0');
    return '$startYear-$endShort';
  }

  /// Formats a document number: `<prefix>/<FY>/<number padded to 4>`.
  static String formatNumber(String prefix, String financialYear, int number) =>
      '$prefix/$financialYear/${number.toString().padLeft(4, '0')}';

  /// Atomically allocates and returns the next document number.
  ///
  /// [docType] must be one of [DocTypes]; [prefix] defaults to the store's
  /// configured prefix in `store_settings`, or the built-in default prefix.
  /// [date] selects the financial year (defaults to today) — numbers restart
  /// at 1 each financial year.
  Future<String> nextDocumentNumber({
    required String docType,
    String? prefix,
    DateTime? date,
  }) async {
    String? resolvedPrefix = prefix;
    if (resolvedPrefix == null || resolvedPrefix.isEmpty) {
      resolvedPrefix = await _configuredPrefix(docType);
    }
    resolvedPrefix ??= DocTypes.defaultPrefixes[docType];
    if (resolvedPrefix == null || resolvedPrefix.isEmpty) {
      throw ArgumentError.value(
        docType,
        'docType',
        'unknown document type; pass an explicit prefix',
      );
    }
    final finalPrefix = resolvedPrefix;
    final fy = financialYearFor(date ?? DateTime.now());

    return _db.transaction(() async {
      final rows =
          await (_db.select(_db.documentSequences)..where(
                (t) => t.docType.equals(docType) & t.financialYear.equals(fy),
              ))
              .get();
      final int issued;
      if (rows.isEmpty) {
        issued = 1;
        await _db
            .into(_db.documentSequences)
            .insert(
              DocumentSequencesCompanion.insert(
                docType: docType,
                prefix: finalPrefix,
                financialYear: fy,
                nextNumber: Value(issued),
              ),
            );
      } else {
        issued = rows.single.nextNumber + 1;
        await (_db.update(_db.documentSequences)..where(
              (t) => t.docType.equals(docType) & t.financialYear.equals(fy),
            ))
            .write(
              DocumentSequencesCompanion(
                prefix: Value(finalPrefix),
                nextNumber: Value(issued),
              ),
            );
      }
      return formatNumber(finalPrefix, fy, issued);
    });
  }

  Future<String?> _configuredPrefix(String docType) async {
    try {
      final row = await (_db.select(
        _db.storeSettings,
      )..where((s) => s.id.equals('default'))).getSingleOrNull();
      if (row == null) return null;
      return switch (docType) {
        DocTypes.sale => row.salePrefix,
        DocTypes.purchase => row.purchasePrefix,
        DocTypes.saleReturn => row.saleReturnPrefix,
        DocTypes.purchaseReturn => row.purchaseReturnPrefix,
        DocTypes.purchaseOrder => row.purchaseOrderPrefix,
        DocTypes.prescription => row.prescriptionPrefix,
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }

  Future<List<DocumentSequence>> getSequences() =>
      _db.select(_db.documentSequences).get();

  /// Updates the last-issued sequence number for ([docType], [financialYear]).
  /// The next issued document will be `lastIssuedNumber + 1`.
  Future<void> setLastIssuedNumber({
    required String docType,
    required String financialYear,
    required int lastIssuedNumber,
    required String prefix,
  }) async {
    if (lastIssuedNumber < 0) {
      throw ArgumentError.value(
        lastIssuedNumber,
        'lastIssuedNumber',
        'cannot be negative',
      );
    }
    await _db.transaction(() async {
      final rows =
          await (_db.select(_db.documentSequences)..where(
                (t) =>
                    t.docType.equals(docType) &
                    t.financialYear.equals(financialYear),
              ))
              .get();
      if (rows.isEmpty) {
        await _db
            .into(_db.documentSequences)
            .insert(
              DocumentSequencesCompanion.insert(
                docType: docType,
                prefix: prefix,
                financialYear: financialYear,
                nextNumber: Value(lastIssuedNumber),
              ),
            );
      } else {
        await (_db.update(_db.documentSequences)..where(
              (t) =>
                  t.docType.equals(docType) &
                  t.financialYear.equals(financialYear),
            ))
            .write(
              DocumentSequencesCompanion(
                prefix: Value(prefix),
                nextNumber: Value(lastIssuedNumber),
              ),
            );
      }
    });
  }
}
