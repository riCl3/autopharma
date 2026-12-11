import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/reporting/csv_builder.dart';
import 'package:autopharma/core/reporting/export_service.dart';

void main() {
  group('CsvBuilder', () {
    test('quotes fields containing comma, quote or newline', () {
      final csv = CsvBuilder.buildCsv(
        headers: ['name', 'note'],
        rows: [
          ['a,b', 'say "hi"'],
          ['line1\nline2', null],
          ['plain', 42],
        ],
      );
      expect(
        csv,
        'name,note\r\n'
        '"a,b","say ""hi"""\r\n'
        '"line1\nline2",\r\n'
        'plain,42\r\n',
      );
    });
  });

  group('ExportService', () {
    late Directory tempDir;
    const service = ExportService();

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('autopharma_exp_');
    });

    tearDown(() => tempDir.delete(recursive: true));

    test('writeCsv creates exports dir and file with content', () async {
      final file = await service.writeCsv(
        fileName: 'sales',
        headers: ['a'],
        rows: [
          [1],
        ],
        directory: tempDir,
      );
      expect(file.path, contains('exports'));
      expect(await file.readAsString(), 'a\r\n1\r\n');
    });

    test('buildPdf produces a PDF document (A4 and thermal)', () async {
      for (final thermal in <double?>[null, 80]) {
        final bytes = await service.buildPdf(
          title: 'Dummy Report',
          headers: ['Item', 'Qty'],
          rows: [
            ['Paracetamol', 5],
          ],
          thermalWidthMm: thermal,
        );
        final header = String.fromCharCodes(bytes.take(4));
        expect(header, '%PDF');
        expect(bytes.length, greaterThan(500));
      }
    });
  });
}
