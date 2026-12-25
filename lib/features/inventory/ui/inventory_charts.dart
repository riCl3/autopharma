import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/chart_animation.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

/// Batch counts grouped by expiry window.
class _ExpiryBucket {
  const _ExpiryBucket(this.label, this.count, this.color);

  final String label;
  final int count;
  final Color color;
}

List<_ExpiryBucket> _expiryBuckets(InventoryState state, AppTokens tokens) {
  var expired = 0;
  var within30 = 0;
  var within60 = 0;
  var within90 = 0;
  var later = 0;

  for (final row in state.batchRows) {
    final expiry = row.batch.expiryDate;
    if (expiry == null) {
      later++;
      continue;
    }
    if (isBatchExpired(expiry)) {
      expired++;
      continue;
    }
    final days = daysUntilExpiry(expiry) ?? 0;
    if (days <= 30) {
      within30++;
    } else if (days <= 60) {
      within60++;
    } else if (days <= 90) {
      within90++;
    } else {
      later++;
    }
  }

  return [
    _ExpiryBucket('Expired', expired, tokens.danger),
    _ExpiryBucket('≤30d', within30, tokens.warning),
    _ExpiryBucket('31–60d', within60, tokens.info),
    _ExpiryBucket('61–90d', within90, tokens.purple),
    _ExpiryBucket('90d+', later, tokens.success),
  ];
}

/// Card showing how many batches fall into each expiry window.
class ExpiryTimelineChart extends StatelessWidget {
  const ExpiryTimelineChart({super.key, required this.state});

  final InventoryState state;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final buckets = _expiryBuckets(state, tokens);
    final maxCount = buckets.fold<int>(0, (max, b) => math.max(max, b.count));
    final maxY = math.max(1, maxCount + 1).toDouble();

    return _ChartCard(
      title: 'Expiry timeline',
      subtitle: 'Batches by remaining shelf life',
      child: SizedBox(
        height: 190,
        child: ChartEntrance(
          builder: (progress) => BarChart(
            BarChartData(
              alignment: BarChartAlignment.spaceAround,
              maxY: maxY,
              minY: 0,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: math.max(1, (maxY / 4).ceilToDouble()),
                getDrawingHorizontalLine: (value) => FlLine(
                  color: tokens.border.withValues(alpha: 0.7),
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 28,
                    interval: math.max(1, (maxY / 4).ceilToDouble()),
                    getTitlesWidget: (value, meta) => SideTitleWidget(
                      meta: meta,
                      space: 6,
                      child: Text(
                        value.toInt().toString(),
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: tokens.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 26,
                    getTitlesWidget: (value, meta) {
                      final index = value.toInt();
                      if (index < 0 || index >= buckets.length) {
                        return const SizedBox.shrink();
                      }
                      return SideTitleWidget(
                        meta: meta,
                        space: 8,
                        child: Text(
                          buckets[index].label,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: tokens.textMuted,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => tokens.surfaceAlt,
                  tooltipBorderRadius: BorderRadius.circular(10),
                  tooltipBorder: BorderSide(color: tokens.border),
                  getTooltipItem: (group, groupIndex, rod, rodIndex) {
                    final bucket = buckets[group.x];
                    return BarTooltipItem(
                      '${bucket.label}\n',
                      TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: tokens.textSecondary,
                      ),
                      children: [
                        TextSpan(
                          text: '${bucket.count} batches',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              barGroups: List.generate(buckets.length, (index) {
                final bucket = buckets[index];
                return BarChartGroupData(
                  x: index,
                  barRods: [
                    BarChartRodData(
                      toY: bucket.count.toDouble() * progress,
                      width: 18,
                      color: bucket.color,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                      ),
                    ),
                  ],
                );
              }),
            ),
            duration: chartAnimationDuration,
            curve: chartAnimationCurve,
          ),
        ),
      ),
    );
  }
}

/// Card comparing usable and expired stock units.
class StockCompositionChart extends StatelessWidget {
  const StockCompositionChart({super.key, required this.state});

  final InventoryState state;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final usable = state.totalUsableUnits;
    final expired = state.items.fold<int>(
      0,
      (sum, item) =>
          sum +
          item.batches
              .where((b) => isBatchExpired(b.expiryDate))
              .fold<int>(0, (s, b) => s + b.quantity),
    );
    final total = usable + expired;

    return _ChartCard(
      title: 'Stock composition',
      subtitle: 'Usable vs expired units',
      child: Column(
        children: [
          SizedBox(
            height: 160,
            child: total == 0
                ? Center(
                    child: Text(
                      'No stock recorded yet',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: tokens.textMuted,
                      ),
                    ),
                  )
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      PieChart(
                        PieChartData(
                          sectionsSpace: 2,
                          centerSpaceRadius: 48,
                          startDegreeOffset: -90,
                          sections: [
                            PieChartSectionData(
                              value: usable.toDouble(),
                              color: tokens.primary,
                              radius: 22,
                              showTitle: false,
                            ),
                            PieChartSectionData(
                              value: expired.toDouble(),
                              color: tokens.danger,
                              radius: 22,
                              showTitle: false,
                            ),
                          ],
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            CurrencyUtils.formatNumber(usable),
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: tokens.textPrimary,
                              letterSpacing: -0.5,
                              height: 1.1,
                            ),
                          ),
                          Text(
                            'usable units',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _LegendDot(
                color: tokens.primary,
                label: 'Usable ${CurrencyUtils.formatNumber(usable)}',
              ),
              const SizedBox(width: 18),
              _LegendDot(
                color: tokens.danger,
                label: 'Expired ${CurrencyUtils.formatNumber(expired)}',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: tokens.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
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
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}
