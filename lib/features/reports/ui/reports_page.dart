import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/reporting/export_service.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/sparkline.dart';
import 'package:autopharma/core/widgets/status_pill.dart';
import 'package:autopharma/features/branches/domain/branch_notifier.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/employees/ui/permission_guard.dart';
import 'package:autopharma/features/reports/data/reports_repository.dart';
import 'package:autopharma/features/reports/domain/reports_notifier.dart';
import 'package:autopharma/features/reports/ui/reports_charts.dart';
import 'package:autopharma/features/reports/ui/reports_tables.dart';

/// Analytics: period KPIs, revenue/orders/AOV trends, weekday and
/// time-of-day patterns, bestsellers, customer mix and inventory health.
/// Every figure is aggregated from the local DB by [ReportsRepository];
/// panels with no underlying data say so instead of drawing fake charts.
class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  int _tabIndex = 0;
  int _rangeDays = 30;
  SalesReportKind _salesKind = SalesReportKind.daily;
  StockReportKind _stockKind = StockReportKind.currentStock;
  bool _exporting = false;

  Future<void> _refresh() async {
    ref.invalidate(reportsNotifierProvider);
    await ref.read(reportsNotifierProvider.future);
  }

  Future<void> _pickDateRange(DateTime currentFrom, DateTime currentTo) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: DateTimeRange(
        start: dates.DateUtils.startOfDay(currentFrom),
        end: dates.DateUtils.startOfDay(currentTo),
      ),
    );
    if (picked == null || !mounted) return;
    await ref
        .read(reportsNotifierProvider.notifier)
        .setDateRange(picked.start, picked.end);
  }

  Future<void> _applyPresetDays(int days) async {
    final now = DateTime.now();
    final to = DateTime(now.year, now.month, now.day, 23, 59, 59);
    final from = dates.DateUtils.startOfDay(
      now.subtract(Duration(days: days - 1)),
    );
    await ref.read(reportsNotifierProvider.notifier).setDateRange(from, to);
  }

  Future<void> _exportCsv(ReportTableSpec spec) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final file = await const ExportService().writeCsv(
        fileName: spec.fileSlug,
        headers: spec.headers,
        rows: spec.rows,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('CSV saved: ${file.path}')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('CSV export failed: $e')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportPdf(ReportTableSpec spec, {required bool print}) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      const exporter = ExportService();
      final bytes = await exporter.buildPdf(
        title: spec.title,
        subtitle: spec.subtitle,
        headers: spec.headers,
        rows: spec.rows,
        footerLines: spec.footerLines,
        landscape: spec.landscape,
      );
      if (print) {
        await exporter.printPdf(bytes, name: spec.fileSlug);
      } else {
        final file = await exporter.writePdf(
          fileName: spec.fileSlug,
          bytes: bytes,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('PDF saved: ${file.path}')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('PDF export failed: $e')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGuard(
      permission: AppPermission.viewReports,
      featureName: 'Analytics & Reports',
      child: ref
          .watch(reportsNotifierProvider)
          .when(
            loading: () => const _ReportsPlaceholder(
              message: 'Loading analytics…',
            ),
            error: (error, _) => _ReportsPlaceholder(
              message: 'Could not load analytics.',
              detail: error.toString(),
              onRetry: () => ref.invalidate(reportsNotifierProvider),
            ),
            data: _buildContent,
          ),
    );
  }

  List<DailyPoint> _slice(ReportsData data, int days) =>
      data.daily.length > days
      ? data.daily.sublist(data.daily.length - days)
      : data.daily;

  Widget _buildContent(ReportsData data) {
    final tokens = context.tokens;
    final period = _slice(data, _rangeDays);
    final hasSales = data.hasSales;
    final periodOrders = period.fold<int>(0, (sum, p) => sum + p.orders);
    final periodRevenue = _periodRevenue(period);
    final periodAov = periodOrders == 0
        ? 0
        : (periodRevenue / periodOrders).round();

    final now = DateTime.now();
    final rangeFrom =
        data.rangeFrom ??
        dates.DateUtils.startOfDay(now.subtract(const Duration(days: 29)));
    final rangeTo = data.rangeTo ?? now;
    final rangeLabel =
        '${dates.DateUtils.short(rangeFrom)} – ${dates.DateUtils.display(rangeTo)}';

    return RefreshIndicator(
      onRefresh: _refresh,
      color: tokens.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: [
          _buildHeader(),
          const SizedBox(height: 14),
          _ReportsTabStrip(
            activeIndex: _tabIndex,
            onChanged: (i) => setState(() => _tabIndex = i),
          ),
          const SizedBox(height: 20),
          if (_tabIndex == 0) ...[
            _buildKpiStrip(data, period),
          const SizedBox(height: 26),
          const _SectionLabel('Sales performance'),
          const SizedBox(height: 12),
          _Panel(
            title: 'Revenue trend',
            subtitle: hasSales
                ? '${CurrencyUtils.format(_periodRevenue(period))} in the '
                      'last $_rangeDays days'
                : 'Daily revenue',
            child: hasSales
                ? SizedBox(height: 260, child: RevenueTrendChart(points: period))
                : const _PanelEmpty('No sales recorded yet.'),
          ),
          const SizedBox(height: 16),
          _twoColumn(
            _Panel(
              title: 'Orders per day',
              subtitle: 'Completed bills',
              trailing: hasSales
                  ? _PanelFigure('$periodOrders')
                  : null,
              child: hasSales
                  ? SizedBox(height: 210, child: DailyOrdersChart(points: period))
                  : const _PanelEmpty('No orders yet.'),
            ),
            _Panel(
              title: 'Average order value',
              subtitle: 'Revenue per bill, per day',
              trailing: hasSales
                  ? _PanelFigure(CurrencyUtils.format(periodAov))
                  : null,
              child: hasSales
                  ? SizedBox(
                      height: 210,
                      child: AvgOrderValueChart(points: period),
                    )
                  : const _PanelEmpty('No orders yet.'),
            ),
          ),
          const SizedBox(height: 16),
          _twoColumn(
            _Panel(
              title: 'Revenue by weekday',
              subtitle: 'Last $reportsWindowDays days',
              child: hasSales
                  ? SizedBox(
                      height: 210,
                      child: CategoryBarChart(
                        labels: const [
                          'Mon',
                          'Tue',
                          'Wed',
                          'Thu',
                          'Fri',
                          'Sat',
                          'Sun',
                        ],
                        values: [
                          for (final cents in data.weekdayCents) cents / 100,
                        ],
                        currencyAxis: true,
                        tooltipPrefix: (v) =>
                            CurrencyUtils.formatDecimal(v),
                      ),
                    )
                  : const _PanelEmpty('No sales recorded yet.'),
            ),
            _Panel(
              title: 'Revenue share',
              subtitle: 'Top medicines, last $reportsWindowDays days',
              child: data.topMedicines.isEmpty
                  ? const _PanelEmpty('No item sales yet.')
                  : AnalyticsDonut(
                      slices: _revenueShareSlices(data),
                      centerValue: CurrencyUtils.format(
                        data.topMedicines.fold<int>(
                          0,
                          (sum, m) => sum + m.revenueCents,
                        ),
                      ),
                      centerLabel: 'item revenue',
                    ),
            ),
          ),
          const SizedBox(height: 26),
          const _SectionLabel('Products & timing'),
          const SizedBox(height: 12),
          _twoColumn(
            _Panel(
              title: 'Bestselling medicines',
              subtitle: 'By revenue, last $reportsWindowDays days',
              child: data.topMedicines.isEmpty
                  ? const _PanelEmpty('Nothing sold yet.')
                  : ShareBars(
                      rows: [
                        for (final med in data.topMedicines.take(6))
                          ShareBarRow(
                            med.name,
                            data.topMedicines.first.revenueCents <= 0
                                ? 0
                                : med.revenueCents /
                                      data.topMedicines.first.revenueCents,
                            '${CurrencyUtils.format(med.revenueCents)} · ${med.units} units',
                          ),
                      ],
                    ),
            ),
            _Panel(
              title: 'Orders by time of day',
              subtitle: 'When the counter is busy (orders, last '
                  '$reportsWindowDays days)',
              child: hasSales
                  ? SizedBox(
                      height: 210,
                      child: CategoryBarChart(
                        labels: [for (final b in data.timeOfDay) b.label],
                        values: [for (final b in data.timeOfDay) b.count.toDouble()],
                        tooltipPrefix: (v) => '${v.toInt()}',
                        tooltipSuffix: ' orders',
                      ),
                    )
                  : const _PanelEmpty('No orders yet.'),
            ),
          ),
          const SizedBox(height: 16),
          _buildCustomersPanel(data),
          const SizedBox(height: 26),
          const _SectionLabel('Inventory health'),
          const SizedBox(height: 12),
          _twoColumn(
            _Panel(
              title: 'Stock health',
              subtitle: 'Medicines by availability',
              trailing: data.expiredUnits > 0
                  ? StatusPill(
                      label: '${data.expiredUnits} expired units',
                      color: tokens.danger,
                    )
                  : null,
              child: AnalyticsDonut(
                slices: _stockSlices(data),
                centerValue: '${data.inStockCount + data.lowStockCount + data.outOfStockCount}',
                centerLabel: 'medicines',
              ),
            ),
            _Panel(
              title: 'Expiry timeline',
              subtitle: 'Batches by remaining shelf life',
              child: SizedBox(
                height: 210,
                child: CategoryBarChart(
                  labels: [for (final b in data.expiryBuckets) b.label],
                  values: [
                    for (final b in data.expiryBuckets) b.count.toDouble(),
                  ],
                  colors: _expiryColors(tokens),
                  tooltipPrefix: (v) => '${v.toInt()}',
                  tooltipSuffix: ' batches',
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _Panel(
            title: 'Stock adjustments',
            subtitle: 'Manual corrections recorded, by reason',
            child: data.adjustmentsByReason.isEmpty
                ? const _PanelEmpty('No adjustments recorded.')
                : ShareBars(
                    rows: [
                      for (final bucket in data.adjustmentsByReason)
                        ShareBarRow(
                          bucket.label,
                          data.adjustmentsByReason.first.count <= 0
                              ? 0
                              : bucket.count /
                                    data.adjustmentsByReason.first.count,
                          '${bucket.count}×',
                          color: tokens.warning,
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 8),
          ] else if (_tabIndex == 1) ...[
            ..._buildSalesReportsView(data, rangeFrom, rangeTo, rangeLabel),
          ] else ...[
            ..._buildStockReportsView(data, rangeFrom, rangeTo, rangeLabel),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildSalesReportsView(
    ReportsData data,
    DateTime from,
    DateTime to,
    String rangeLabel,
  ) {
    final tokens = context.tokens;
    final spec = buildSalesReportTable(_salesKind, data, rangeLabel);
    return [
      ReportsFilterExportBar(
        from: from,
        to: to,
        exporting: _exporting,
        onPresetDays: _applyPresetDays,
        onPickCustomRange: () => _pickDateRange(from, to),
        onExportCsv: () => _exportCsv(spec),
        onExportPdf: () => _exportPdf(spec, print: false),
        onPrint: () => _exportPdf(spec, print: true),
      ),
      const SizedBox(height: 14),
      _buildBranchFilterRow(data),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final kind in SalesReportKind.values)
            _ReportKindChip(
              label: kind.label,
              selected: kind == _salesKind,
              onTap: () => setState(() => _salesKind = kind),
            ),
        ],
      ),
      if (_salesKind == SalesReportKind.grossProfit) ...[
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.border),
          ),
          child: Wrap(
            spacing: 28,
            runSpacing: 14,
            children: [
              _KpiCell(
                label: 'GROSS SALES',
                value: CurrencyUtils.format(data.periodGrossSalesCents),
                caption: rangeLabel,
              ),
              _KpiCell(
                label: 'TAXABLE SALES',
                value: CurrencyUtils.format(data.periodTaxableSalesCents),
                caption: 'Excl. GST',
              ),
              _KpiCell(
                label: 'PURCHASE COGS',
                value: CurrencyUtils.format(data.periodCogsCents),
                caption: 'Batch purchase cost',
              ),
              _KpiCell(
                label: 'EST. GROSS PROFIT',
                value: CurrencyUtils.format(data.periodGrossProfitCents),
                caption: data.periodTaxableSalesCents > 0
                    ? '${(data.periodGrossProfitCents * 100 / data.periodTaxableSalesCents).toStringAsFixed(1)}% margin'
                    : 'No sales in window',
                valueColor: tokens.success,
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 16),
      ReportDataPanel(spec: spec),
      const SizedBox(height: 12),
    ];
  }

  Widget _buildBranchFilterRow(ReportsData data) {
    final user = ref.watch(authNotifierProvider).asData?.value.currentUser;
    final canViewAll = BranchConstants.canAccessAllBranches(user);
    final branches =
        ref.watch(branchesNotifierProvider).asData?.value ?? const <Branch>[];
    if (!canViewAll || branches.isEmpty) return const SizedBox.shrink();

    final current = branches.any((b) => b.id == data.selectedBranchId)
        ? data.selectedBranchId
        : null;
    return Row(
      children: [
        SizedBox(
          width: 260,
          child: DropdownButtonFormField<String?>(
            initialValue: current,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Outlet / Branch filter',
              isDense: true,
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('All Branches'),
              ),
              for (final b in branches)
                DropdownMenuItem<String?>(
                  value: b.id,
                  child: Text('${b.name} (${b.code})'),
                ),
            ],
            onChanged: (val) => ref
                .read(reportsNotifierProvider.notifier)
                .setBranchFilter(val),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildStockReportsView(
    ReportsData data,
    DateTime from,
    DateTime to,
    String rangeLabel,
  ) {
    final spec = buildStockReportTable(_stockKind, data, rangeLabel);
    return [
      ReportsFilterExportBar(
        from: from,
        to: to,
        exporting: _exporting,
        onPresetDays: _applyPresetDays,
        onPickCustomRange: () => _pickDateRange(from, to),
        onExportCsv: () => _exportCsv(spec),
        onExportPdf: () => _exportPdf(spec, print: false),
        onPrint: () => _exportPdf(spec, print: true),
      ),
      const SizedBox(height: 14),
      _buildBranchFilterRow(data),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final kind in StockReportKind.values)
            _ReportKindChip(
              label: kind.label,
              selected: kind == _stockKind,
              onTap: () => setState(() => _stockKind = kind),
            ),
        ],
      ),
      const SizedBox(height: 16),
      ReportDataPanel(spec: spec),
      const SizedBox(height: 12),
    ];
  }

  // ------------------------------------------------------------------ pieces

  Widget _buildHeader() {
    final tokens = context.tokens;
    return LayoutBuilder(
      builder: (context, constraints) {
        final title = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Reports',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: tokens.textPrimary,
                letterSpacing: -0.5,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'Financial, GST, stock and operational insights — from the local database',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: tokens.textSecondary,
                height: 1.4,
              ),
            ),
          ],
        );
        if (_tabIndex != 0) return title;
        final selector = _RangeSelector(
          days: _rangeDays,
          onChanged: (days) => setState(() => _rangeDays = days),
        );
        if (constraints.maxWidth < 560) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              const SizedBox(height: 12),
              selector,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: title),
            const SizedBox(width: 16),
            selector,
          ],
        );
      },
    );
  }

  int _periodRevenue(List<DailyPoint> period) =>
      period.fold(0, (sum, p) => sum + p.cents);

  Widget _buildKpiStrip(ReportsData data, List<DailyPoint> period) {
    final tokens = context.tokens;
    final revenue = _periodRevenue(period);
    final orders = period.fold<int>(0, (sum, p) => sum + p.orders);
    final units = period.fold<int>(0, (sum, p) => sum + p.units);
    final aov = orders == 0 ? 0 : (revenue / orders).round();

    // Compare against the equally long slice just before this period.
    String revenueCaption = 'No prior period to compare';
    if (_rangeDays < reportsWindowDays) {
      final end = data.daily.length - _rangeDays;
      final prior = data.daily.sublist(end - _rangeDays, end);
      final priorRevenue = _periodRevenue(prior);
      if (priorRevenue > 0) {
        final pct = ((revenue - priorRevenue) / priorRevenue * 100).round();
        revenueCaption =
            '${pct >= 0 ? '+' : ''}$pct% vs prior $_rangeDays days';
      } else if (revenue > 0) {
        revenueCaption = 'No revenue in prior $_rangeDays days';
      }
    }

    final cells = <Widget>[
      _KpiCell(
        label: 'Revenue',
        value: CurrencyUtils.format(revenue),
        caption: revenueCaption,
        emphasize: true,
        sparklineValues: [for (final p in period) p.cents / 100],
      ),
      _KpiCell(
        label: 'Orders',
        value: '$orders',
        caption: '$units units sold',
        sparklineValues: [for (final p in period) p.orders.toDouble()],
      ),
      _KpiCell(
        label: 'Avg order value',
        value: CurrencyUtils.format(aov),
        caption: orders == 0 ? 'No orders in period' : 'Per completed bill',
      ),
      _KpiCell(
        label: 'Stock value',
        value: CurrencyUtils.format(data.stockValueCents),
        caption: '${CurrencyUtils.formatNumber(data.usableUnits)} usable '
            'units at selling price',
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final decoration = _flatSurface(tokens);
        if (constraints.maxWidth >= 720) {
          return Container(
            decoration: decoration,
            child: IntrinsicHeight(
              child: Row(
                children: [
                  for (var i = 0; i < cells.length; i++) ...[
                    if (i > 0)
                      VerticalDivider(width: 1, color: tokens.border),
                    Expanded(child: cells[i]),
                  ],
                ],
              ),
            ),
          );
        }
        return Container(
          decoration: decoration,
          child: Column(
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: cells[0]),
                    VerticalDivider(width: 1, color: tokens.border),
                    Expanded(child: cells[1]),
                  ],
                ),
              ),
              Divider(height: 1, color: tokens.border),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: cells[2]),
                    VerticalDivider(width: 1, color: tokens.border),
                    Expanded(child: cells[3]),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _twoColumn(Widget left, Widget right) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 980) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left),
              const SizedBox(width: 16),
              Expanded(child: right),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [left, const SizedBox(height: 16), right],
        );
      },
    );
  }

  Widget _buildCustomersPanel(ReportsData data) {
    final tokens = context.tokens;
    final totalRevenue =
        data.knownCustomerRevenueCents + data.walkInRevenueCents;
    final hasSales = data.hasSales;

    final statsRow = Wrap(
      spacing: 24,
      runSpacing: 8,
      children: [
        _StatInline(
          label: 'Customers on file',
          value: '${data.totalCustomers}',
        ),
        _StatInline(label: 'Repeat buyers', value: '${data.repeatCustomers}'),
        _StatInline(
          label: 'One-time buyers',
          value: '${data.oneTimeCustomers}',
        ),
      ],
    );

    Widget body;
    if (!hasSales) {
      body = const _PanelEmpty('No sales recorded yet.');
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          statsRow,
          const SizedBox(height: 20),
          AnalyticsDonut(
            slices: [
              DonutSlice(
                'Named customers',
                data.knownCustomerRevenueCents.toDouble(),
                tokens.primary,
                CurrencyUtils.format(data.knownCustomerRevenueCents),
              ),
              DonutSlice(
                'Walk-in (no customer)',
                data.walkInRevenueCents.toDouble(),
                tokens.info,
                CurrencyUtils.format(data.walkInRevenueCents),
              ),
            ],
            centerValue: CurrencyUtils.format(totalRevenue),
            centerLabel: 'revenue',
          ),
          if (data.topCustomers.isNotEmpty) ...[
            const SizedBox(height: 20),
            Divider(height: 1, color: tokens.border),
            const SizedBox(height: 16),
            Text(
              'TOP CUSTOMERS BY SPEND',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: tokens.textMuted,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 12),
            ShareBars(
              rows: [
                for (final customer in data.topCustomers)
                  ShareBarRow(
                    customer.name,
                    data.topCustomers.first.revenueCents <= 0
                        ? 0
                        : customer.revenueCents /
                              data.topCustomers.first.revenueCents,
                    '${CurrencyUtils.format(customer.revenueCents)} · ${customer.orders} orders',
                    color: tokens.info,
                  ),
              ],
            ),
          ],
        ],
      );
    }

    return _Panel(
      title: 'Customers',
      subtitle: 'Who the revenue comes from, last $reportsWindowDays days',
      child: body,
    );
  }

  List<DonutSlice> _revenueShareSlices(ReportsData data) {
    final tokens = context.tokens;
    final palette = [
      tokens.primary,
      tokens.info,
      tokens.purple,
      tokens.warning,
      tokens.danger,
    ];
    final slices = <DonutSlice>[];
    var shown = 0;
    final top = data.topMedicines.take(5).toList();
    for (var i = 0; i < top.length; i++) {
      slices.add(
        DonutSlice(
          top[i].name,
          top[i].revenueCents.toDouble(),
          palette[i % palette.length],
          CurrencyUtils.format(top[i].revenueCents),
        ),
      );
      shown += top[i].revenueCents;
    }
    final total = data.topMedicines.fold<int>(
      0,
      (sum, m) => sum + m.revenueCents,
    );
    if (total > shown) {
      slices.add(
        DonutSlice(
          'Everything else',
          (total - shown).toDouble(),
          tokens.textMuted,
          CurrencyUtils.format(total - shown),
        ),
      );
    }
    return slices;
  }

  List<DonutSlice> _stockSlices(ReportsData data) {
    final tokens = context.tokens;
    return [
      DonutSlice(
        'In stock',
        data.inStockCount.toDouble(),
        tokens.success,
        '${data.inStockCount} medicines',
      ),
      DonutSlice(
        'Low stock',
        data.lowStockCount.toDouble(),
        tokens.warning,
        '${data.lowStockCount} medicines',
      ),
      DonutSlice(
        'Out of stock',
        data.outOfStockCount.toDouble(),
        tokens.danger,
        '${data.outOfStockCount} medicines',
      ),
    ];
  }

  List<Color> _expiryColors(AppTokens tokens) => [
    tokens.danger,
    tokens.warning,
    tokens.info,
    tokens.purple,
    tokens.success,
  ];

  BoxDecoration _flatSurface(AppTokens tokens) => BoxDecoration(
    color: tokens.surface,
    borderRadius: BorderRadius.circular(12),
    border: Border.all(color: tokens.border),
  );
}

/// Headline figure pinned top-right of a panel (chart stands alone).
class _PanelFigure extends StatelessWidget {
  const _PanelFigure(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Text(
      text,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: tokens.textPrimary,
        letterSpacing: -0.4,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// Editorial divider between panel groups: micro-label + hairline.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: tokens.textMuted,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(child: Divider(height: 1, color: tokens.border)),
      ],
    );
  }
}

/// Flat panel chrome shared by every chart on this page.
class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                        letterSpacing: -0.1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 12),
                trailing!,
              ],
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

class _PanelEmpty extends StatelessWidget {
  const _PanelEmpty(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SizedBox(
      height: 120,
      child: Center(
        child: Text(
          message,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: tokens.textMuted,
          ),
        ),
      ),
    );
  }
}

/// 30D / 90D / 180D selector — filters the trend panels for real.
class _RangeSelector extends StatelessWidget {
  const _RangeSelector({required this.days, required this.onChanged});

  final int days;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    Widget segment(int value, String label) {
      final selected = days == value;
      return GestureDetector(
        onTap: () => onChanged(value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? tokens.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected ? tokens.border : Colors.transparent,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? tokens.textPrimary : tokens.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          segment(30, '30D'),
          segment(90, '90D'),
          segment(180, '180D'),
        ],
      ),
    );
  }
}

class _KpiCell extends StatelessWidget {
  const _KpiCell({
    required this.label,
    required this.value,
    required this.caption,
    this.emphasize = false,
    this.sparklineValues,
    this.valueColor,
  });

  final String label;
  final String value;
  final String caption;
  final bool emphasize;
  final List<double>? sparklineValues;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: tokens.textMuted,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: emphasize ? 26 : 22,
              fontWeight: FontWeight.w700,
              color: valueColor ?? tokens.textPrimary,
              letterSpacing: -0.5,
              height: 1.15,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: tokens.textSecondary,
            ),
          ),
          if (sparklineValues != null && sparklineValues!.length > 1) ...[
            const SizedBox(height: 10),
            Sparkline(values: sparklineValues!, height: 30),
          ],
        ],
      ),
    );
  }
}

class _StatInline extends StatelessWidget {
  const _StatInline({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: tokens.textPrimary,
            letterSpacing: -0.4,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 11.5,
            color: tokens.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// Static loading/error state (no infinite animation), header stays put.
class _ReportsTabStrip extends StatelessWidget {
  const _ReportsTabStrip({
    required this.activeIndex,
    required this.onChanged,
  });

  final int activeIndex;
  final ValueChanged<int> onChanged;

  static const _labels = ['Analytics', 'Sales & Finance', 'Stock Reports'];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < _labels.length; i++)
          Material(
            color: i == activeIndex ? tokens.primary : tokens.surface,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onChanged(i),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: i == activeIndex ? tokens.primary : tokens.border,
                  ),
                ),
                child: Text(
                  _labels[i],
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: i == activeIndex ? tokens.surface : tokens.textPrimary,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ReportKindChip extends StatelessWidget {
  const _ReportKindChip({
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
      color: selected ? tokens.textPrimary : tokens.surface,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? tokens.textPrimary : tokens.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? tokens.surface : tokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportsPlaceholder extends StatelessWidget {
  const _ReportsPlaceholder({required this.message, this.detail, this.onRetry});

  final String message;
  final String? detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Text(
          'Analytics',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: tokens.textPrimary,
            letterSpacing: -0.5,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                message,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.textPrimary,
                ),
              ),
              if (detail != null) ...[
                const SizedBox(height: 6),
                Text(
                  detail!,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
              if (onRetry != null) ...[
                const SizedBox(height: 12),
                OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
