import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

import 'csv_builder.dart';
import 'pdf_report_builder.dart';

/// Shared export/print service (plan F4): CSV files under
/// `<app documents>/exports`, table PDFs, and printing via the platform
/// print dialog (A4 or thermal-width PDF). Used by sales, purchases and
/// reports so none of them re-implement export logic.
class ExportService {
  const ExportService();

  /// Directory CSVs are written to; injectable for tests.
  Future<Directory> exportsDirectory({Directory? override}) async {
    final base = override ?? await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'exports'));
    await dir.create(recursive: true);
    return dir;
  }

  /// Writes a CSV file and returns it.
  Future<File> writeCsv({
    required String fileName,
    required List<String> headers,
    required List<List<Object?>> rows,
    Directory? directory,
  }) async {
    final dir = await exportsDirectory(override: directory);
    final file = File(p.join(dir.path, _withExtension(fileName, '.csv')));
    await file.writeAsString(CsvBuilder.buildCsv(headers: headers, rows: rows));
    return file;
  }

  /// Builds a tabular PDF (A4, or thermal-width when [thermalWidthMm] set).
  Future<Uint8List> buildPdf({
    required String title,
    required List<String> headers,
    required List<List<Object?>> rows,
    List<String> footerLines = const [],
    String? subtitle,
    bool landscape = false,
    double? thermalWidthMm,
  }) {
    return PdfReportBuilder.buildTablePdf(
      title: title,
      headers: headers,
      rows: rows,
      footerLines: footerLines,
      subtitle: subtitle,
      landscape: landscape,
      thermalWidthMm: thermalWidthMm,
    );
  }

  /// Writes PDF [bytes] under the exports directory and returns the file.
  Future<File> writePdf({
    required String fileName,
    required Uint8List bytes,
    Directory? directory,
  }) async {
    final dir = await exportsDirectory(override: directory);
    final file = File(p.join(dir.path, _withExtension(fileName, '.pdf')));
    await file.writeAsBytes(bytes);
    return file;
  }

  /// Sends a PDF to the platform print dialog / printer.
  Future<bool> printPdf(Uint8List bytes, {String name = 'document'}) {
    return Printing.layoutPdf(name: name, onLayout: (_) async => bytes);
  }

  /// Opens the platform share sheet / save-as dialog for a PDF.
  Future<bool> sharePdf(Uint8List bytes, {String fileName = 'document'}) {
    return Printing.sharePdf(
      bytes: bytes,
      filename: _withExtension(fileName, '.pdf'),
    );
  }

  static String _withExtension(String fileName, String extension) {
    final safe = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return safe.endsWith(extension) ? safe : '$safe$extension';
  }
}
