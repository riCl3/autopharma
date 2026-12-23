import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/reporting/pdf_report_builder.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;

/// Fallback store identity printed on invoices when no [StoreSetting] row is
/// passed.
abstract final class InvoiceStoreInfo {
  static const String name = 'Pharmaxy Pharmacy';
  static const String address = '123 Main Road, India';
  static const String gstin = '29ABCDE1234F1Z5';
  static const String phone = '9876500000';
}

/// Converts a paise amount to Indian-system words, e.g.
/// 123456 → "One Thousand Two Hundred Thirty Four Rupees Only"
/// (paise part appended when non-zero).
String amountInWords(int paise) {
  if (paise == 0) return 'Zero Rupees Only';
  final rupees = paise ~/ 100;
  final remainder = paise % 100;
  final words = _indianWords(rupees);
  final capitalized = words.isEmpty
      ? ''
      : '${words[0].toUpperCase()}${words.substring(1)}';
  return remainder == 0
      ? '$capitalized Rupees Only'
      : '$capitalized Rupees and ${_indianWords(remainder)} Paise Only';
}

String _indianWords(int n) {
  const ones = [
    '',
    'One',
    'Two',
    'Three',
    'Four',
    'Five',
    'Six',
    'Seven',
    'Eight',
    'Nine',
    'Ten',
    'Eleven',
    'Twelve',
    'Thirteen',
    'Fourteen',
    'Fifteen',
    'Sixteen',
    'Seventeen',
    'Eighteen',
    'Nineteen',
  ];
  const tens = [
    '',
    '',
    'Twenty',
    'Thirty',
    'Forty',
    'Fifty',
    'Sixty',
    'Seventy',
    'Eighty',
    'Ninety',
  ];
  String twoDigits(int v) {
    if (v < 20) return ones[v];
    return '${tens[v ~/ 10]}${v % 10 == 0 ? '' : ' ${ones[v % 10]}'}';
  }

  if (n == 0) return 'Zero';
  final parts = <String>[];
  if (n >= 10000000) {
    parts.add('${_indianWords(n ~/ 10000000)} Crore');
    n %= 10000000;
  }
  if (n >= 100000) {
    parts.add('${twoDigits(n ~/ 100000)} Lakh');
    n %= 100000;
  }
  if (n >= 1000) {
    parts.add('${twoDigits(n ~/ 1000)} Thousand');
    n %= 1000;
  }
  if (n >= 100) {
    parts.add('${ones[n ~/ 100]} Hundred');
    n %= 100;
  }
  if (n > 0) parts.add(twoDigits(n));
  return parts.join(' ');
}

/// Builds a GST tax invoice PDF (plan SA6): A4 by default, or thermal
/// width (80mm) when [thermalWidthMm] is set. Totals come from the sale
/// header; tax breakup is aggregated rate-wise from the lines.
Future<Uint8List> buildInvoicePdf({
  required Sale sale,
  required List<SaleItem> items,
  List<Payment> payments = const [],
  String? customerName,
  StoreSetting? settings,
  double? thermalWidthMm,
}) async {
  final theme = await loadPdfTheme();
  final doc = pw.Document(
    title: 'Invoice ${sale.invoiceNo ?? sale.id}',
    theme: theme,
  );
  final pageFormat = thermalWidthMm != null
      ? PdfPageFormat(thermalWidthMm * PdfPageFormat.mm, 297 * PdfPageFormat.mm)
      : PdfPageFormat.a4;

  final storeName = settings?.storeName ?? InvoiceStoreInfo.name;
  final storeAddress = settings?.address ?? InvoiceStoreInfo.address;
  final storeGstin = settings?.gstin ?? InvoiceStoreInfo.gstin;
  final storePhone = settings?.phone ?? InvoiceStoreInfo.phone;
  final storeEmail = settings?.email;
  final footerText =
      settings?.invoiceFooter ??
      'Thank you. Please retain this invoice for returns.';

  pw.ImageProvider? logoImage;
  final logoPath = settings?.logoPath;
  if (logoPath != null && logoPath.isNotEmpty) {
    try {
      final f = File(logoPath);
      if (await f.exists()) {
        logoImage = pw.MemoryImage(await f.readAsBytes());
      }
    } catch (_) {
      logoImage = null;
    }
  }

  final rateWise = <int, (int, int)>{};
  for (final item in items) {
    final rate = item.gstRate ?? 0;
    final prev = rateWise[rate] ?? (0, 0);
    rateWise[rate] = (prev.$1 + item.taxableCents, prev.$2 + item.taxCents);
  }
  final rates = rateWise.keys.toList()..sort();

  // The bundled Inter subset has no ₹ glyph; print "Rs." in PDFs.
  String amt(int cents) => CurrencyUtils.format(cents).replaceAll('₹', 'Rs. ');

  pw.Widget cell(Object? value, {bool header = false, bool right = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      child: pw.Text(
        (value?.toString() ?? '').replaceAll('₹', 'Rs. '),
        textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
        style: pw.TextStyle(
          fontSize: header ? 9 : 8.5,
          fontWeight: header ? pw.FontWeight.bold : null,
        ),
      ),
    );
  }

  doc.addPage(
    pw.MultiPage(
      pageFormat: pageFormat,
      margin: const pw.EdgeInsets.all(24),
      build: (context) => [
        if (logoImage != null) ...[
          pw.Center(
            child: pw.Image(logoImage, height: 42, fit: pw.BoxFit.contain),
          ),
          pw.SizedBox(height: 6),
        ],
        pw.Center(
          child: pw.Text(
            storeName,
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
          ),
        ),
        pw.Center(
          child: pw.Text(
            [
              if (storeAddress.isNotEmpty) storeAddress,
              if (storeGstin.isNotEmpty) 'GSTIN $storeGstin',
              if (storePhone.isNotEmpty) storePhone,
              if (storeEmail != null && storeEmail.isNotEmpty) storeEmail,
            ].join(' · '),
            style: const pw.TextStyle(fontSize: 9),
          ),
        ),
        pw.SizedBox(height: 6),
        pw.Center(
          child: pw.Text(
            'TAX INVOICE',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Invoice No: ${sale.invoiceNo ?? sale.id}'),
            pw.Text('Date: ${dates.DateUtils.display(sale.saleDate)}'),
          ],
        ),
        if (customerName != null) pw.Text('Customer: $customerName'),
        if (sale.status != 'completed')
          pw.Text('Status: ${sale.status.toUpperCase()}'),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headers: [
            cell('#', header: true),
            cell('Item', header: true),
            cell('HSN', header: true),
            cell('Qty', header: true, right: true),
            cell('Rate', header: true, right: true),
            cell('Taxable', header: true, right: true),
            cell('GST%', header: true, right: true),
            cell('Tax', header: true, right: true),
            cell('Amount', header: true, right: true),
          ],
          data: [
            for (var i = 0; i < items.length; i++)
              [
                cell('${i + 1}'),
                cell(items[i].medicineName ?? items[i].medicineId),
                cell(items[i].hsnCode ?? '-'),
                cell('${items[i].quantity}', right: true),
                cell(amt(items[i].unitPriceCents), right: true),
                cell(amt(items[i].taxableCents), right: true),
                cell('${items[i].gstRate ?? 0}', right: true),
                cell(amt(items[i].taxCents), right: true),
                cell(amt(items[i].lineTotalCents), right: true),
              ],
          ],
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          cellAlignment: pw.Alignment.centerLeft,
        ),
        pw.SizedBox(height: 12),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text('Subtotal: ${amt(sale.subtotalCents)}'),
              if (sale.discountCents > 0)
                pw.Text('Less: Discount (${amt(sale.discountCents)})'),
              pw.Text('Taxable: ${amt(sale.taxableCents)}'),
              pw.Text('Tax: ${amt(sale.taxCents)}'),
              if (sale.roundOffCents != 0)
                pw.Text('Round off: ${amt(sale.roundOffCents)}'),
              pw.Text(
                'Total: ${amt(sale.totalCents)}',
                style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              pw.Text('Paid: ${amt(sale.paidCents)}'),
              if (sale.dueCents > 0)
                pw.Text('Balance due: ${amt(sale.dueCents)}'),
            ],
          ),
        ),
        pw.SizedBox(height: 8),
        pw.Text(
          'Tax breakup:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
        ),
        for (final rate in rates)
          pw.Text(
            'GST $rate%: Taxable ${amt(rateWise[rate]!.$1)} · '
            'Tax ${amt(rateWise[rate]!.$2)}',
            style: const pw.TextStyle(fontSize: 9),
          ),
        if (payments.isNotEmpty) ...[
          pw.SizedBox(height: 8),
          pw.Text(
            'Payments: ${payments.map((p) => '${p.mode} ${amt(p.amountCents)}').join(' · ')}',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
        pw.SizedBox(height: 10),
        pw.Text(
          'Amount in words: ${amountInWords(sale.totalCents)}',
          style: const pw.TextStyle(fontSize: 10),
        ),
        pw.SizedBox(height: 16),
        pw.Text(
          footerText,
          style: const pw.TextStyle(fontSize: 9),
        ),
      ],
    ),
  );
  return doc.save();
}
