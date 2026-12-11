import 'package:drift/drift.dart';

import 'package:autopharma/core/database/app_database.dart';

/// Logical document kinds with their default prefixes (plan A2/F3).
abstract final class DocTypes {
  static const String sale = 'sale';
  static const String purchase = 'purchase';
  static const String saleReturn = 'saleReturn';
  static const String purchaseReturn = 'purchaseReturn';
  static const String purchaseOrder = 'purchaseOrder';

  static const Map<String, String> defaultPrefixes = {
    sale: 'INV',
    purchase: 'PUR',
    saleReturn: 'SR',
    purchaseReturn: 'PR',
    purchaseOrder: 'PO',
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
  /// [docType] must be one of [DocTypes]; [prefix] defaults to the
  /// registered prefix for the type. [date] selects the financial year
  /// (defaults to today) — numbers restart at 1 each financial year.
  Future<String> nextDocumentNumber({
    required String docType,
    String? prefix,
    DateTime? date,
  }) async {
    final resolvedPrefix = prefix ?? DocTypes.defaultPrefixes[docType];
    if (resolvedPrefix == null || resolvedPrefix.isEmpty) {
      throw ArgumentError.value(
        docType,
        'docType',
        'unknown document type; pass an explicit prefix',
      );
    }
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
                prefix: resolvedPrefix,
                financialYear: fy,
                nextNumber: Value(issued),
              ),
            );
      } else {
        issued = rows.single.nextNumber + 1;
        await (_db.update(_db.documentSequences)..where(
              (t) => t.docType.equals(docType) & t.financialYear.equals(fy),
            ))
            .write(DocumentSequencesCompanion(nextNumber: Value(issued)));
      }
      return formatNumber(resolvedPrefix, fy, issued);
    });
  }
}
