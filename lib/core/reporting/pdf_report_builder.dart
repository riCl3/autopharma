import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Builds simple tabular PDF reports (plan F4/A5): A4 by default, or a
/// thermal-width page when [thermalWidthMm] is given.
class PdfReportBuilder {
  PdfReportBuilder._();

  static Future<Uint8List> buildTablePdf({
    required String title,
    required List<String> headers,
    required List<List<Object?>> rows,
    List<String> footerLines = const [],
    String? subtitle,
    bool landscape = false,
    double? thermalWidthMm,
  }) async {
    final doc = pw.Document(title: title);
    final pageFormat = thermalWidthMm != null
        ? PdfPageFormat(
            thermalWidthMm * PdfPageFormat.mm,
            297 * PdfPageFormat.mm,
          )
        : landscape
        ? PdfPageFormat.a4.landscape
        : PdfPageFormat.a4;

    pw.Widget cell(Object? value, {bool header = false}) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: pw.Text(
          value?.toString() ?? '',
          style: pw.TextStyle(
            fontSize: header ? 10 : 9,
            fontWeight: header ? pw.FontWeight.bold : null,
          ),
        ),
      );
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          pw.Text(
            title,
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          if (subtitle != null) ...[
            pw.SizedBox(height: 4),
            pw.Text(subtitle, style: const pw.TextStyle(fontSize: 10)),
          ],
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: headers.map((h) => cell(h, header: true)).toList(),
            data: [for (final row in rows) row.map((v) => cell(v)).toList()],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            cellAlignment: pw.Alignment.centerLeft,
          ),
          for (final line in footerLines) ...[
            pw.SizedBox(height: 4),
            pw.Text(line, style: const pw.TextStyle(fontSize: 10)),
          ],
        ],
      ),
    );
    return doc.save();
  }
}
