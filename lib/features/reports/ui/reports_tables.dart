import 'package:material_ui/material_ui.dart';

import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/features/reports/data/reports_repository.dart';

enum SalesReportKind {
  daily('Daily Sales', 'daily_sales'),
  monthly('Monthly Sales', 'monthly_sales'),
  yearly('Yearly Sales', 'yearly_sales'),
  purchases('Purchases', 'purchase_report'),
  grossProfit('Gross Profit', 'gross_profit'),
  gst('GST Summary', 'gst_summary'),
  payments('Payments', 'payment_methods'),
  customerDues('Customer Dues', 'customer_dues'),
  supplierOutstanding('Supplier Dues', 'supplier_outstandings'),
  branchSummary('Branch Report', 'branch_summary');

  const SalesReportKind(this.label, this.slug);
  final String label;
  final String slug;
}

enum StockReportKind {
  currentStock('Current Stock', 'current_stock'),
  lowStock('Low Stock', 'low_stock'),
  expiry('Expiry Report', 'expiry_report'),
  expired('Expired Stock', 'expired_stock'),
  adjustments('Adjustments', 'stock_adjustments'),
  medicineSales('Medicine Sales', 'medicine_sales');

  const StockReportKind(this.label, this.slug);
  final String label;
  final String slug;
}

/// Tabular report descriptor used both for UI rendering and CSV/PDF export.
class ReportTableSpec {
  const ReportTableSpec({
    required this.title,
    required this.subtitle,
    required this.fileSlug,
    required this.headers,
    required this.rows,
    this.footerLines = const [],
    this.numericColumns = const {},
    this.emptyMessage = 'No records in the selected period.',
    this.landscape = true,
  });

  final String title;
  final String subtitle;
  final String fileSlug;
  final List<String> headers;
  final List<List<String>> rows;
  final List<String> footerLines;
  final Set<int> numericColumns;
  final String emptyMessage;
  final bool landscape;
}

String _fmt(int cents) => CurrencyUtils.format(cents);

ReportTableSpec buildSalesReportTable(
  SalesReportKind kind,
  ReportsData data,
  String rangeLabel,
) {
  switch (kind) {
    case SalesReportKind.daily:
      return _salesPeriodSpec(
        title: 'Daily Sales Report',
        subtitle: 'Completed bills grouped by day ($rangeLabel)',
        fileSlug: kind.slug,
        firstHeader: 'Date',
        rows: data.dailySalesReport,
      );
    case SalesReportKind.monthly:
      return _salesPeriodSpec(
        title: 'Monthly Sales Report',
        subtitle: 'Completed bills grouped by month ($rangeLabel)',
        fileSlug: kind.slug,
        firstHeader: 'Month',
        rows: data.monthlySalesReport,
      );
    case SalesReportKind.yearly:
      return _salesPeriodSpec(
        title: 'Yearly Sales Report',
        subtitle: 'Completed bills grouped by year ($rangeLabel)',
        fileSlug: kind.slug,
        firstHeader: 'Year',
        rows: data.yearlySalesReport,
      );
    case SalesReportKind.grossProfit:
      final margin = data.periodTaxableSalesCents > 0
          ? (data.periodGrossProfitCents * 100 / data.periodTaxableSalesCents)
          : 0.0;
      return ReportTableSpec(
        title: 'Gross Profit Report',
        subtitle:
            'Taxable revenue minus batch purchase COGS ($rangeLabel) • Margin ${margin.toStringAsFixed(1)}%',
        fileSlug: kind.slug,
        headers: const [
          'Date',
          'Bills',
          'Gross Sales',
          'Discount',
          'Taxable',
          'GST',
          'Est. Profit',
        ],
        numericColumns: const {1, 2, 3, 4, 5, 6},
        rows: [
          for (final r in data.dailySalesReport)
            [
              r.label,
              '${r.billsCount}',
              _fmt(r.totalCents),
              _fmt(r.discountCents),
              _fmt(r.taxableCents),
              _fmt(r.taxCents),
              _fmt(r.profitCents),
            ],
        ],
        footerLines: [
          'Gross Sales: ${_fmt(data.periodGrossSalesCents)}   |   Taxable: ${_fmt(data.periodTaxableSalesCents)}   |   COGS: ${_fmt(data.periodCogsCents)}   |   Gross Profit: ${_fmt(data.periodGrossProfitCents)}',
        ],
      );
    case SalesReportKind.purchases:
      var total = 0;
      var paid = 0;
      var due = 0;
      for (final p in data.purchaseReport) {
        total += p.totalCents;
        paid += p.paidCents;
        due += p.dueCents;
      }
      return ReportTableSpec(
        title: 'Purchase Report',
        subtitle: 'Supplier invoices received ($rangeLabel)',
        fileSlug: kind.slug,
        headers: const [
          'Doc #',
          'Invoice Date',
          'Supplier',
          'Supplier Inv',
          'Taxable',
          'GST',
          'Total',
          'Paid',
          'Due',
        ],
        numericColumns: const {4, 5, 6, 7, 8},
        rows: [
          for (final p in data.purchaseReport)
            [
              p.docNumber,
              dates.DateUtils.iso(p.invoiceDate),
              p.supplierName,
              p.invoiceNo ?? '—',
              _fmt(p.taxableCents),
              _fmt(p.taxCents),
              _fmt(p.totalCents),
              _fmt(p.paidCents),
              _fmt(p.dueCents),
            ],
        ],
        footerLines: [
          'Purchases: ${data.purchaseReport.length}   |   Total: ${_fmt(total)}   |   Paid: ${_fmt(paid)}   |   Due: ${_fmt(due)}',
        ],
      );
    case SalesReportKind.gst:
      var taxable = 0;
      var cgst = 0;
      var sgst = 0;
      var gross = 0;
      for (final g in data.gstSummary) {
        taxable += g.taxableCents;
        cgst += g.cgstCents;
        sgst += g.sgstCents;
        gross += g.grossCents;
      }
      return ReportTableSpec(
        title: 'GST Sales Summary',
        subtitle: 'Slab-wise output tax split into CGST & SGST ($rangeLabel)',
        fileSlug: kind.slug,
        headers: const [
          'GST Slab',
          'Line Items',
          'Taxable Value',
          'CGST',
          'SGST',
          'Total GST',
          'Gross Sales',
        ],
        numericColumns: const {1, 2, 3, 4, 5, 6},
        rows: [
          for (final g in data.gstSummary)
            [
              '${g.gstRate}%',
              '${g.lineCount}',
              _fmt(g.taxableCents),
              _fmt(g.cgstCents),
              _fmt(g.sgstCents),
              _fmt(g.taxCents),
              _fmt(g.grossCents),
            ],
        ],
        footerLines: [
          'Taxable: ${_fmt(taxable)}   |   CGST: ${_fmt(cgst)}   |   SGST: ${_fmt(sgst)}   |   Total GST: ${_fmt(cgst + sgst)}   |   Gross: ${_fmt(gross)}',
        ],
      );
    case SalesReportKind.payments:
      final totalCollected = data.paymentSummary.fold<int>(
        0,
        (s, r) => s + r.amountCents,
      );
      return ReportTableSpec(
        title: 'Payment-Method Summary',
        subtitle: 'Collections by tender mode ($rangeLabel)',
        fileSlug: kind.slug,
        landscape: false,
        headers: const ['Payment Mode', 'Entries', 'Amount', 'Share'],
        numericColumns: const {1, 2, 3},
        rows: [
          for (final r in data.paymentSummary)
            [
              r.label,
              '${r.count}',
              _fmt(r.amountCents),
              totalCollected > 0
                  ? '${(r.amountCents * 100 / totalCollected).toStringAsFixed(1)}%'
                  : '0.0%',
            ],
        ],
        footerLines: ['Total Tendered: ${_fmt(totalCollected)}'],
      );
    case SalesReportKind.customerDues:
      final totalDue = data.customerDues.fold<int>(
        0,
        (s, r) => s + r.outstandingCents,
      );
      return ReportTableSpec(
        title: 'Customer Dues Report',
        subtitle: 'Customers with pending receivable balances',
        fileSlug: kind.slug,
        landscape: false,
        emptyMessage: 'No pending customer dues.',
        headers: const [
          'Customer',
          'Phone',
          'Bills',
          'Total Billed',
          'Outstanding Due',
        ],
        numericColumns: const {2, 3, 4},
        rows: [
          for (final c in data.customerDues)
            [
              c.name,
              c.phone ?? '—',
              '${c.billsCount}',
              _fmt(c.totalBilledCents),
              _fmt(c.outstandingCents),
            ],
        ],
        footerLines: [
          'Pending Accounts: ${data.customerDues.length}   |   Total Receivable: ${_fmt(totalDue)}',
        ],
      );
    case SalesReportKind.supplierOutstanding:
      final totalPayable = data.supplierOutstandings.fold<int>(
        0,
        (s, r) => s + r.outstandingCents,
      );
      return ReportTableSpec(
        title: 'Supplier Outstanding Report',
        subtitle: 'Suppliers with unpaid balances after payments & returns',
        fileSlug: kind.slug,
        emptyMessage: 'No pending supplier payables.',
        headers: const [
          'Supplier',
          'GSTIN',
          'Phone',
          'Purchases',
          'Paid',
          'Returns',
          'Outstanding',
        ],
        numericColumns: const {3, 4, 5, 6},
        rows: [
          for (final s in data.supplierOutstandings)
            [
              s.name,
              s.gstin ?? '—',
              s.phone ?? '—',
              _fmt(s.purchasesCents),
              _fmt(s.paymentsCents),
              _fmt(s.returnsCents),
              _fmt(s.outstandingCents),
            ],
        ],
        footerLines: [
          'Suppliers with Balance: ${data.supplierOutstandings.length}   |   Total Payable: ${_fmt(totalPayable)}',
        ],
      );
    case SalesReportKind.branchSummary:
      var rev = 0;
      var profit = 0;
      var stockVal = 0;
      for (final b in data.branchSummary) {
        rev += b.revenueCents;
        profit += b.profitCents;
        stockVal += b.stockValueCents;
      }
      return ReportTableSpec(
        title: 'Branch-Wise Performance Report',
        subtitle: 'Outlet sales, profit, purchases & live stock valuation ($rangeLabel)',
        fileSlug: kind.slug,
        emptyMessage: 'No branch data found.',
        headers: const [
          'Branch',
          'Code',
          'Bills',
          'Sales',
          'GST',
          'Est. Profit',
          'Purchases',
          'Stock Units',
          'Stock Value',
        ],
        numericColumns: const {2, 3, 4, 5, 6, 7, 8},
        rows: [
          for (final b in data.branchSummary)
            [
              b.branchName,
              b.branchCode,
              '${b.billsCount}',
              _fmt(b.revenueCents),
              _fmt(b.taxCents),
              _fmt(b.profitCents),
              _fmt(b.purchasesCents),
              '${b.stockUnits}',
              _fmt(b.stockValueCents),
            ],
        ],
        footerLines: [
          'Branches: ${data.branchSummary.length}   |   Total Sales: ${_fmt(rev)}   |   Total Profit: ${_fmt(profit)}   |   Total Stock Value: ${_fmt(stockVal)}',
        ],
      );
  }
}

ReportTableSpec _salesPeriodSpec({
  required String title,
  required String subtitle,
  required String fileSlug,
  required String firstHeader,
  required List<SalesPeriodRow> rows,
}) {
  var bills = 0;
  var gross = 0;
  var tax = 0;
  var profit = 0;
  for (final r in rows) {
    bills += r.billsCount;
    gross += r.totalCents;
    tax += r.taxCents;
    profit += r.profitCents;
  }
  return ReportTableSpec(
    title: title,
    subtitle: subtitle,
    fileSlug: fileSlug,
    headers: [
      firstHeader,
      'Bills',
      'Subtotal',
      'Discount',
      'Taxable',
      'GST',
      'Total',
      'Est. Profit',
    ],
    numericColumns: const {1, 2, 3, 4, 5, 6, 7},
    rows: [
      for (final r in rows)
        [
          r.label,
          '${r.billsCount}',
          _fmt(r.subtotalCents),
          _fmt(r.discountCents),
          _fmt(r.taxableCents),
          _fmt(r.taxCents),
          _fmt(r.totalCents),
          _fmt(r.profitCents),
        ],
    ],
    footerLines: [
      'Bills: $bills   |   Total Sales: ${_fmt(gross)}   |   Total GST: ${_fmt(tax)}   |   Est. Profit: ${_fmt(profit)}',
    ],
  );
}

ReportTableSpec buildStockReportTable(
  StockReportKind kind,
  ReportsData data,
  String rangeLabel,
) {
  switch (kind) {
    case StockReportKind.currentStock:
      var costTotal = 0;
      var retailTotal = 0;
      for (final s in data.currentStockReport) {
        costTotal += s.costValueCents;
        retailTotal += s.retailValueCents;
      }
      return ReportTableSpec(
        title: 'Current Stock Report',
        subtitle: 'Live medicine-wise stock quantities and valuation',
        fileSlug: kind.slug,
        emptyMessage: 'No stock items found.',
        headers: const [
          'Medicine',
          'Category',
          'Rack',
          'Batches',
          'Usable Qty',
          'Expired Qty',
          'Cost Value',
          'MRP Value',
        ],
        numericColumns: const {3, 4, 5, 6, 7},
        rows: [
          for (final s in data.currentStockReport)
            [
              s.medicineName,
              s.category ?? '—',
              s.rack ?? '—',
              '${s.batchCount}',
              '${s.usableUnits}',
              '${s.expiredUnits}',
              _fmt(s.costValueCents),
              _fmt(s.retailValueCents),
            ],
        ],
        footerLines: [
          'SKUs: ${data.currentStockReport.length}   |   Purchase Value: ${_fmt(costTotal)}   |   Retail Value: ${_fmt(retailTotal)}',
        ],
      );
    case StockReportKind.lowStock:
      return ReportTableSpec(
        title: 'Low-Stock Report',
        subtitle: 'Medicines at or below minimum reorder threshold',
        fileSlug: kind.slug,
        landscape: false,
        emptyMessage: 'All medicines are above minimum stock levels.',
        headers: const ['Medicine', 'Usable Qty', 'Min Level', 'Shortfall'],
        numericColumns: const {1, 2, 3},
        rows: [
          for (final l in data.lowStockReport)
            [
              l.medicineName,
              '${l.usableUnits}',
              '${l.minStockLevel}',
              '${l.shortfall}',
            ],
        ],
        footerLines: ['Low-Stock Medicines: ${data.lowStockReport.length}'],
      );
    case StockReportKind.expiry:
      final loss = data.expiryReport.fold<int>(
        0,
        (s, r) => s + r.costValueCents,
      );
      return ReportTableSpec(
        title: 'Expiry Report (Next 90 Days)',
        subtitle: 'Unexpired batches expiring within 90 days',
        fileSlug: kind.slug,
        emptyMessage: 'No batches expiring within the next 90 days.',
        headers: const [
          'Medicine',
          'Batch #',
          'Expiry Date',
          'Days Left',
          'Qty',
          'Purchase Value',
        ],
        numericColumns: const {3, 4, 5},
        rows: [
          for (final e in data.expiryReport)
            [
              e.medicineName,
              e.batchNumber,
              dates.DateUtils.iso(e.expiryDate),
              '${e.daysDelta}d',
              '${e.quantity}',
              _fmt(e.costValueCents),
            ],
        ],
        footerLines: [
          'Near-Expiry Batches: ${data.expiryReport.length}   |   At-Risk Value: ${_fmt(loss)}',
        ],
      );
    case StockReportKind.expired:
      final loss = data.expiredStockReport.fold<int>(
        0,
        (s, r) => s + r.costValueCents,
      );
      return ReportTableSpec(
        title: 'Expired Stock Report',
        subtitle: 'Expired batches still carrying on-hand units',
        fileSlug: kind.slug,
        emptyMessage: 'No expired stock on hand.',
        headers: const [
          'Medicine',
          'Batch #',
          'Expired On',
          'Days Past',
          'Qty',
          'Loss Value',
        ],
        numericColumns: const {3, 4, 5},
        rows: [
          for (final e in data.expiredStockReport)
            [
              e.medicineName,
              e.batchNumber,
              dates.DateUtils.iso(e.expiryDate),
              '${e.daysDelta.abs()}d',
              '${e.quantity}',
              _fmt(e.costValueCents),
            ],
        ],
        footerLines: [
          'Expired Batches: ${data.expiredStockReport.length}   |   Loss Value: ${_fmt(loss)}',
        ],
      );
    case StockReportKind.adjustments:
      return ReportTableSpec(
        title: 'Stock Adjustment History',
        subtitle: 'Manual inventory adjustments ($rangeLabel)',
        fileSlug: kind.slug,
        emptyMessage: 'No stock adjustments in this period.',
        headers: const [
          'Date',
          'Medicine',
          'Batch #',
          'Reason',
          'Delta',
          'Note',
        ],
        numericColumns: const {4},
        rows: [
          for (final a in data.adjustmentHistoryReport)
            [
              dates.DateUtils.iso(a.date),
              a.medicineName,
              a.batchNumber,
              a.reason,
              a.quantityDelta > 0 ? '+${a.quantityDelta}' : '${a.quantityDelta}',
              a.note ?? '—',
            ],
        ],
        footerLines: ['Entries: ${data.adjustmentHistoryReport.length}'],
      );
    case StockReportKind.medicineSales:
      final units = data.medicineSalesReport.fold<int>(0, (s, m) => s + m.units);
      final rev = data.medicineSalesReport.fold<int>(
        0,
        (s, m) => s + m.revenueCents,
      );
      return ReportTableSpec(
        title: 'Medicine-Wise Sales Report',
        subtitle: 'Completed bill quantities, revenue & profit ($rangeLabel)',
        fileSlug: kind.slug,
        headers: const [
          'Medicine',
          'Units Sold',
          'Taxable',
          'GST',
          'Revenue',
          'Est. Profit',
        ],
        numericColumns: const {1, 2, 3, 4, 5},
        rows: [
          for (final m in data.medicineSalesReport)
            [
              m.name,
              '${m.units}',
              _fmt(m.taxableCents),
              _fmt(m.taxCents),
              _fmt(m.revenueCents),
              _fmt(m.profitCents),
            ],
        ],
        footerLines: [
          'Medicines Sold: ${data.medicineSalesReport.length}   |   Total Units: $units   |   Revenue: ${_fmt(rev)}',
        ],
      );
  }
}

/// Filter bar + CSV/PDF/Print actions shared across Sales & Finance and Stock tabs.
class ReportsFilterExportBar extends StatelessWidget {
  const ReportsFilterExportBar({
    super.key,
    required this.from,
    required this.to,
    required this.exporting,
    required this.onPresetDays,
    required this.onPickCustomRange,
    required this.onExportCsv,
    required this.onExportPdf,
    required this.onPrint,
  });

  final DateTime from;
  final DateTime to;
  final bool exporting;
  final ValueChanged<int> onPresetDays;
  final VoidCallback onPickCustomRange;
  final VoidCallback onExportCsv;
  final VoidCallback onExportPdf;
  final VoidCallback onPrint;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final activeDays = dates.DateUtils.startOfDay(
      to,
    ).difference(dates.DateUtils.startOfDay(from)).inDays + 1;
    final rangeText =
        '${dates.DateUtils.short(from)} – ${dates.DateUtils.display(to)}';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final filters = Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final days in const [7, 30, 90, 365])
                _PresetPill(
                  label: '${days}D',
                  selected: activeDays == days,
                  onTap: () => onPresetDays(days),
                ),
              OutlinedButton.icon(
                onPressed: onPickCustomRange,
                icon: const Icon(Icons.date_range_outlined, size: 16),
                label: Text(rangeText),
              ),
            ],
          );
          final actions = Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: exporting ? null : onExportCsv,
                icon: const Icon(Icons.table_view_outlined, size: 16),
                label: const Text('Export CSV'),
              ),
              OutlinedButton.icon(
                onPressed: exporting ? null : onExportPdf,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                label: const Text('Save PDF'),
              ),
              FilledButton.icon(
                onPressed: exporting ? null : onPrint,
                icon: const Icon(Icons.print_outlined, size: 16),
                label: const Text('Print'),
              ),
            ],
          );

          if (constraints.maxWidth < 760) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                filters,
                const SizedBox(height: 10),
                actions,
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: filters),
              const SizedBox(width: 12),
              actions,
            ],
          );
        },
      ),
    );
  }
}

class _PresetPill extends StatelessWidget {
  const _PresetPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: selected ? tokens.textPrimary : tokens.surfaceAlt,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? tokens.surface : tokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders a [ReportTableSpec] inside a bordered card with horizontal scroll on
/// narrow screens so wide multi-column GST/stock tables never overflow.
class ReportDataPanel extends StatelessWidget {
  const ReportDataPanel({super.key, required this.spec});

  final ReportTableSpec spec;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            spec.title,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: tokens.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            spec.subtitle,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              color: tokens.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          if (spec.rows.isEmpty)
            Container(
              height: 120,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tokens.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                spec.emptyMessage,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12.5,
                  color: tokens.textMuted,
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: Table(
                      defaultColumnWidth: const IntrinsicColumnWidth(),
                      border: TableBorder(
                        horizontalInside: BorderSide(color: tokens.border),
                        bottom: BorderSide(color: tokens.border),
                      ),
                      children: [
                        TableRow(
                          decoration: BoxDecoration(color: tokens.surfaceAlt),
                          children: [
                            for (var c = 0; c < spec.headers.length; c++)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Text(
                                  spec.headers[c],
                                  textAlign: spec.numericColumns.contains(c)
                                      ? TextAlign.right
                                      : TextAlign.left,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        for (final row in spec.rows)
                          TableRow(
                            children: [
                              for (var c = 0; c < spec.headers.length; c++)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Text(
                                    c < row.length ? row[c] : '',
                                    textAlign: spec.numericColumns.contains(c)
                                        ? TextAlign.right
                                        : TextAlign.left,
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 12.5,
                                      fontWeight: c == 0
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: tokens.textPrimary,
                                      fontFeatures:
                                          spec.numericColumns.contains(c)
                                              ? const [
                                                  FontFeature.tabularFigures(),
                                                ]
                                              : null,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          if (spec.footerLines.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final line in spec.footerLines)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  line,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
