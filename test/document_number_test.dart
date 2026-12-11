import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/data/document_number_service.dart';
import 'package:autopharma/core/database/app_database.dart';

void main() {
  late AppDatabase db;
  late DocumentNumberService service;

  setUp(() {
    db = AppDatabase.custom(NativeDatabase.memory());
    service = DocumentNumberService(db);
  });

  tearDown(() => db.close());

  test('financial year is Apr-Mar', () {
    expect(
      DocumentNumberService.financialYearFor(DateTime(2026, 4, 1)),
      '2026-27',
    );
    expect(
      DocumentNumberService.financialYearFor(DateTime(2027, 3, 31)),
      '2026-27',
    );
    expect(
      DocumentNumberService.financialYearFor(DateTime(2026, 1, 15)),
      '2025-26',
    );
    expect(
      DocumentNumberService.financialYearFor(DateTime(2026, 12, 31)),
      '2026-27',
    );
  });

  test('numbers increment per type with default prefixes', () async {
    final date = DateTime(2026, 5, 10);
    expect(
      await service.nextDocumentNumber(docType: DocTypes.sale, date: date),
      'INV/2026-27/0001',
    );
    expect(
      await service.nextDocumentNumber(docType: DocTypes.sale, date: date),
      'INV/2026-27/0002',
    );
    expect(
      await service.nextDocumentNumber(docType: DocTypes.purchase, date: date),
      'PUR/2026-27/0001',
    );
  });

  test('sequence restarts at each financial year rollover', () async {
    expect(
      await service.nextDocumentNumber(
        docType: DocTypes.sale,
        date: DateTime(2026, 3, 31),
      ),
      'INV/2025-26/0001',
    );
    expect(
      await service.nextDocumentNumber(
        docType: DocTypes.sale,
        date: DateTime(2026, 4, 1),
      ),
      'INV/2026-27/0001',
    );
    expect(
      await service.nextDocumentNumber(
        docType: DocTypes.sale,
        date: DateTime(2026, 4, 2),
      ),
      'INV/2026-27/0002',
    );
  });

  test('concurrent allocations never duplicate a number', () async {
    final date = DateTime(2026, 6, 1);
    final results = await Future.wait([
      for (var i = 0; i < 20; i++)
        service.nextDocumentNumber(docType: DocTypes.saleReturn, date: date),
    ]);
    expect(results.toSet().length, 20);
    expect(results.toSet(), contains('SR/2026-27/0001'));
    expect(results.toSet(), contains('SR/2026-27/0020'));
  });

  test('unknown doc type without prefix is rejected', () async {
    expect(
      () => service.nextDocumentNumber(docType: 'nope'),
      throwsArgumentError,
    );
  });
}
