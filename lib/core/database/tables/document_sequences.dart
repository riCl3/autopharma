import 'package:drift/drift.dart';

/// Per-type, per-financial-year document number sequences (plan F3).
///
/// One row per (docType, financialYear). [nextNumber] holds the last number
/// issued (0 when none issued yet); the document service increments it
/// inside a transaction so numbers are never duplicated.
class DocumentSequences extends Table {
  /// Logical document kind: `sale`, `purchase`, `saleReturn`, `purchaseReturn`.
  TextColumn get docType => text()();

  /// Printable prefix, e.g. `INV`, `PUR`, `SR`, `PR`.
  TextColumn get prefix => text()();

  /// Indian financial year label, e.g. `2026-27`.
  TextColumn get financialYear => text()();

  /// Last number issued in this sequence.
  IntColumn get nextNumber => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {docType, financialYear};
}
