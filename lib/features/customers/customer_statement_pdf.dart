import 'dart:typed_data';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/reporting/pdf_report_builder.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/features/customers/data/customer_repository.dart';

/// Builds a printable/shareable customer account statement PDF.
Future<Uint8List> buildCustomerStatementPdf({
  required Customer customer,
  required CustomerBalance balance,
  required List<CustomerLedgerEntry> ledger,
}) {
  String amt(int cents) => CurrencyUtils.format(cents).replaceAll('₹', 'Rs. ');

  final subtitleParts = <String>[
    if (customer.phone != null) customer.phone!,
    if (customer.gstin != null) 'GSTIN ${customer.gstin}',
    if (customer.address != null) customer.address!,
  ];

  final netLabel = balance.isCredit
      ? 'Credit balance: ${amt(balance.creditBalanceCents)}'
      : 'Outstanding balance: ${amt(balance.outstandingCents)}';

  return PdfReportBuilder.buildTablePdf(
    title: 'Customer Statement — ${customer.name}',
    subtitle: subtitleParts.isEmpty
        ? 'Generated ${dates.DateUtils.display(DateTime.now())}'
        : '${subtitleParts.join(' · ')} · Generated ${dates.DateUtils.display(DateTime.now())}',
    headers: const ['Date', 'Particulars', 'Debit (+)', 'Credit (-)', 'Balance'],
    rows: [
      for (final e in ledger)
        [
          dates.DateUtils.display(e.date),
          e.label,
          e.deltaCents > 0 ? amt(e.deltaCents) : '-',
          e.deltaCents < 0 ? amt(-e.deltaCents) : '-',
          amt(e.balanceCents),
        ],
    ],
    footerLines: [
      'Total bills (${balance.billCount}): ${amt(balance.salesTotalCents)}',
      'Paid at billing: ${amt(balance.posPaymentsCents)}',
      'Payments received: ${amt(balance.paymentsReceivedCents)}',
      if (balance.creditReturnsCents > 0)
        'Credit returns: ${amt(balance.creditReturnsCents)}',
      netLabel,
    ],
  );
}
