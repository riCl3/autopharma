import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/section_header.dart';
import 'package:autopharma/core/widgets/sparkline.dart';
import 'package:autopharma/core/widgets/status_pill.dart';
import 'package:autopharma/features/dashboard/data/dashboard_repository.dart';
import 'package:autopharma/features/dashboard/domain/dashboard_notifier.dart';
import 'package:autopharma/features/dashboard/ui/sales_chart.dart';

/// Dashboard: today's numbers, revenue trend, and the stock/sales that need
/// attention. Everything shown comes from the local DB via
/// [dashboardNotifierProvider] — no placeholder values.
class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  int _rangeDays = 7;

  Future<void> _refresh() async {
    ref.invalidate(dashboardNotifierProvider);
    await ref.read(dashboardNotifierProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    return ref
        .watch(dashboardNotifierProvider)
        .when(
          loading: () =>
              const _DashboardPlaceholder(message: 'Loading today’s numbers…'),
          error: (error, _) => _DashboardPlaceholder(
            message: 'Could not load the dashboard.',
            detail: error.toString(),
            onRetry: () => ref.invalidate(dashboardNotifierProvider),
          ),
          data: _buildContent,
        );
  }

  Widget _buildContent(DashboardViewState view) {
    final tokens = context.tokens;
    final daily = view.daily.length > _rangeDays
        ? view.daily.sublist(view.daily.length - _rangeDays)
        : view.daily;

    return RefreshIndicator(
      onRefresh: _refresh,
      color: tokens.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: [
          _buildHeader(view),
          const SizedBox(height: 20),
          _buildKpiStrip(view),
          const SizedBox(height: 12),
          _buildCollectionStrip(view),
          if (_hasAlerts(view.stats)) ...[
            const SizedBox(height: 12),
            _buildAlertsPanel(view),
          ],
          const SizedBox(height: 28),
          LayoutBuilder(
            builder: (context, constraints) {
              final chart = _buildChartPanel(view, daily);
              final side = _buildSideColumn(view);
              if (constraints.maxWidth >= 980) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 2, child: chart),
                    const SizedBox(width: 16),
                    Expanded(flex: 1, child: side),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [chart, const SizedBox(height: 16), side],
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- header

  Widget _buildHeader(DashboardViewState view) {
    final tokens = context.tokens;
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Overview',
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
          dates.DateUtils.fullDay(DateTime.now()),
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

    final actions = Wrap(
      spacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: () => context.go('/inventory'),
          icon: const Icon(Icons.inventory_2_outlined, size: 17),
          label: const Text('Review inventory'),
        ),
        ElevatedButton.icon(
          onPressed: () => context.go('/pos'),
          icon: const Icon(Icons.point_of_sale_outlined, size: 17),
          label: const Text('New sale'),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 560) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, const SizedBox(height: 12), actions],
          );
        }
        return Row(
          children: [
            Expanded(child: title),
            const SizedBox(width: 16),
            actions,
          ],
        );
      },
    );
  }

  // -------------------------------------------------------------- KPI strip

  /// One bordered surface split by hairlines, instead of four separate
  /// floating cards. Today's revenue leads; the rest are supporting facts.
  Widget _buildKpiStrip(DashboardViewState view) {
    final tokens = context.tokens;
    final stats = view.stats;
    final today = view.daily.isEmpty ? 0 : view.daily.last.cents;
    final yesterday = view.daily.length < 2
        ? 0
        : view.daily[view.daily.length - 2].cents;

    final String revenueCaption;
    if (yesterday > 0) {
      final pct = ((today - yesterday) / yesterday * 100).round();
      final sign = pct >= 0 ? '+' : '';
      revenueCaption = '$sign$pct% vs yesterday';
    } else if (today > 0) {
      revenueCaption = 'No sales yesterday';
    } else {
      revenueCaption = 'No sales yet today';
    }

    final cells = <Widget>[
      _KpiCell(
        label: 'Today’s revenue',
        value: CurrencyUtils.format(stats.todayRevenueCents),
        caption: revenueCaption,
        emphasize: true,
        sparklineValues: [for (final d in view.daily) d.cents / 100],
      ),
      _KpiCell(
        label: 'Bills today',
        value: '${stats.todaySalesCount}',
        caption: '${stats.totalSalesCount} all time',
        onTap: () => context.go('/sales'),
      ),
      _KpiCell(
        label: 'Today’s purchases',
        value: CurrencyUtils.format(stats.todayPurchasesCents),
        caption: '${stats.todayPurchasesCount} invoice(s) today',
        onTap: () => context.go('/purchases'),
      ),
      _KpiCell(
        label: 'Est. gross profit',
        value: CurrencyUtils.format(stats.todayGrossProfitCents),
        caption: '${stats.lowStockCount} low stock · ${stats.totalMedicines} items',
        valueColor: stats.todayGrossProfitCents >= 0
            ? tokens.success
            : tokens.danger,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final twoByTwo = constraints.maxWidth < 720;
        if (!twoByTwo) {
          return Container(
            decoration: _flatSurface(tokens),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  for (var i = 0; i < cells.length; i++) ...[
                    if (i > 0) VerticalDivider(width: 1, color: tokens.border),
                    Expanded(child: cells[i]),
                  ],
                ],
              ),
            ),
          );
        }
        return Container(
          decoration: _flatSurface(tokens),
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

  BoxDecoration _flatSurface(AppTokens tokens) => BoxDecoration(
    color: tokens.surface,
    borderRadius: BorderRadius.circular(12),
    border: Border.all(color: tokens.border),
  );

  // --------------------------------------------------- collections & alerts

  Widget _buildCollectionStrip(DashboardViewState view) {
    final tokens = context.tokens;
    final col = view.stats.todayCollection;
    Widget item(String label, int cents, Color dotColor) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            '$label: ',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12.5,
              color: tokens.textSecondary,
            ),
          ),
          Text(
            CurrencyUtils.format(cents),
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: tokens.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: _flatSurface(tokens),
      child: Wrap(
        spacing: 24,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'TODAY’S COLLECTION',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: tokens.textMuted,
              letterSpacing: 0.8,
            ),
          ),
          item('Cash', col.cashCents, tokens.success),
          item('UPI', col.upiCents, tokens.primary),
          item('Card', col.cardCents, tokens.info),
          item('Credit / Due', col.creditCents, tokens.warning),
        ],
      ),
    );
  }

  bool _hasAlerts(DashboardStats s) =>
      s.lowStockCount > 0 ||
      s.nearExpiryCount > 0 ||
      s.expiredBatchCount > 0 ||
      s.pendingCustomerDuesCount > 0 ||
      s.pendingSupplierPaymentsCount > 0;

  Widget _buildAlertsPanel(DashboardViewState view) {
    final tokens = context.tokens;
    final s = view.stats;

    Widget chip({
      required String label,
      required Color color,
      required IconData icon,
      required VoidCallback onTap,
    }) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.25)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.textPrimary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _flatSurface(tokens),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'IMPORTANT ALERTS',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: tokens.textMuted,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              if (s.lowStockCount > 0)
                chip(
                  label: '${s.lowStockCount} low-stock medicine(s)',
                  color: tokens.warning,
                  icon: Icons.warning_amber_rounded,
                  onTap: () => context.go('/inventory'),
                ),
              if (s.nearExpiryCount > 0)
                chip(
                  label: '${s.nearExpiryCount} batch(es) expiring ≤ 30d',
                  color: tokens.warning,
                  icon: Icons.schedule_rounded,
                  onTap: () => context.go('/expiry'),
                ),
              if (s.expiredBatchCount > 0)
                chip(
                  label: '${s.expiredBatchCount} expired batch(es)',
                  color: tokens.danger,
                  icon: Icons.event_busy_outlined,
                  onTap: () => context.go('/expiry'),
                ),
              if (s.pendingCustomerDuesCount > 0)
                chip(
                  label:
                      '${s.pendingCustomerDuesCount} customer due(s) · ${CurrencyUtils.format(s.pendingCustomerDuesCents)}',
                  color: tokens.info,
                  icon: Icons.people_outline,
                  onTap: () => context.go('/customers'),
                ),
              if (s.pendingSupplierPaymentsCount > 0)
                chip(
                  label:
                      '${s.pendingSupplierPaymentsCount} supplier payable(s) · ${CurrencyUtils.format(s.pendingSupplierPaymentsCents)}',
                  color: tokens.purple,
                  icon: Icons.payments_outlined,
                  onTap: () => context.go('/purchases'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ panels

  Widget _buildChartPanel(DashboardViewState view, List<DailySale> daily) {
    final tokens = context.tokens;
    final totalCents = daily.fold(0, (sum, d) => sum + d.cents);
    final caption = daily.isEmpty || totalCents == 0
        ? 'No revenue in this range yet'
        : '${CurrencyUtils.format(totalCents)} over the last $_rangeDays days';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _flatSurface(tokens),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSectionHeader(
            title: 'Daily revenue',
            subtitle: caption,
            trailing: _buildRangeSelector(tokens),
          ),
          const SizedBox(height: 16),
          SizedBox(height: 240, child: SalesChart(daily: daily)),
        ],
      ),
    );
  }

  Widget _buildRangeSelector(AppTokens tokens) {
    Widget segment(int days, String label) {
      final selected = _rangeDays == days;
      return GestureDetector(
        onTap: () => setState(() => _rangeDays = days),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? tokens.surfaceAlt : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? tokens.border : Colors.transparent,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? tokens.textPrimary : tokens.textSecondary,
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        segment(7, '7D'),
        const SizedBox(width: 2),
        segment(14, '14D'),
        const SizedBox(width: 2),
        segment(30, '30D'),
      ],
    );
  }

  Widget _buildSideColumn(DashboardViewState view) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildAttentionPanel(view),
        const SizedBox(height: 16),
        _buildRecentSalesPanel(view),
      ],
    );
  }

  Widget _buildAttentionPanel(DashboardViewState view) {
    final tokens = context.tokens;
    final items = view.stats.lowStockMedicines.take(6).toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _flatSurface(tokens),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSectionHeader(
            title: 'Needs attention',
            subtitle: items.isEmpty
                ? 'Nothing low right now'
                : 'Lowest stock first',
            trailing: items.isEmpty
                ? null
                : TextButton(
                    onPressed: () => context.go('/inventory'),
                    child: const Text('View all'),
                  ),
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 18,
                    color: tokens.success,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Every medicine is above its threshold.',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            for (var i = 0; i < items.length; i++) ...[
              _AttentionRow(medicine: items[i]),
              if (i != items.length - 1)
                Divider(height: 1, color: tokens.border),
            ],
        ],
      ),
    );
  }

  Widget _buildRecentSalesPanel(DashboardViewState view) {
    final tokens = context.tokens;
    final sales = view.stats.recentSales;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _flatSurface(tokens),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSectionHeader(
            title: 'Recent sales',
            subtitle: sales.isEmpty ? 'No sales yet' : 'Latest first',
            trailing: sales.isEmpty
                ? null
                : TextButton(
                    onPressed: () => context.go('/sales'),
                    child: const Text('View all'),
                  ),
          ),
          const SizedBox(height: 8),
          if (sales.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Sales will appear here once the first bill is made.',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: tokens.textSecondary,
                ),
              ),
            )
          else
            for (var i = 0; i < sales.length; i++) ...[
              InkWell(
                onTap: () => context.go('/sales'),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: [
                      Icon(
                        Icons.receipt_long_outlined,
                        size: 18,
                        color: tokens.textMuted,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              CurrencyUtils.format(sales[i].totalCents),
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                              ),
                            ),
                            Text(
                              dates.DateUtils.displayTime(sales[i].saleDate),
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11.5,
                                color: tokens.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        size: 16,
                        color: tokens.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
              if (i != sales.length - 1)
                Divider(height: 1, color: tokens.border),
            ],
        ],
      ),
    );
  }
}

/// One KPI cell inside the divided strip.
class _KpiCell extends StatelessWidget {
  const _KpiCell({
    required this.label,
    required this.value,
    required this.caption,
    this.valueColor,
    this.emphasize = false,
    this.onTap,
    this.sparklineValues,
  });

  final String label;
  final String value;
  final String caption;
  final Color? valueColor;
  final bool emphasize;
  final VoidCallback? onTap;
  final List<double>? sparklineValues;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final content = Padding(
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

    if (onTap == null) return content;
    return InkWell(onTap: onTap, child: content);
  }
}

/// One low-stock medicine row in the attention panel.
class _AttentionRow extends StatelessWidget {
  const _AttentionRow({required this.medicine});

  final Medicine medicine;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final stock = medicine.stock;
    final threshold = medicine.minStockLevel;
    final out = stock <= 0;

    return InkWell(
      onTap: () => context.go('/inventory'),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    medicine.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.textPrimary,
                    ),
                  ),
                  Text(
                    '$stock in stock · threshold $threshold',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11.5,
                      color: tokens.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (out)
              StatusPill(label: 'Out', color: tokens.danger)
            else
              Text(
                '$stock left',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: tokens.warning,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Static (non-animated) loading/error state: header stays visible so the
/// page never jumps, and tests can settle.
class _DashboardPlaceholder extends StatelessWidget {
  const _DashboardPlaceholder({
    required this.message,
    this.detail,
    this.onRetry,
  });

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
          'Overview',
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
