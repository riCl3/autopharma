import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/chart_animation.dart';
import 'package:autopharma/features/reports/data/reports_repository.dart';

final _dayLabel = DateFormat('MMM d');

TextStyle _axisLabel(AppTokens t) =>
    TextStyle(fontFamily: 'Inter', fontSize: 10, color: t.textMuted);

String _compactCurrency(double value) => '\$${value.toInt()}';

/// Revenue trend over the selected range: one line, soft area fill.
class RevenueTrendChart extends StatelessWidget {
  const RevenueTrendChart({super.key, required this.points});

  final List<DailyPoint> points;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final baseSpots = [
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].cents / 100),
    ];
    final maxY = baseSpots.isEmpty
        ? 10.0
        : math.max(10.0, baseSpots.map((s) => s.y).reduce(math.max) * 1.25);
    final step = points.length > 90
        ? 30
        : points.length > 30
        ? 10
        : points.length > 14
        ? 5
        : 1;

    return ChartEntrance(
      builder: (progress) => LineChart(
        LineChartData(
          minY: 0,
          maxY: maxY,
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => tokens.surfaceAlt,
              tooltipBorder: BorderSide(color: tokens.border),
              getTooltipItems: (spots) => spots.map((spot) {
                final point = points[spot.x.toInt()];
                return LineTooltipItem(
                  '${CurrencyUtils.format(point.cents)}\n${_dayLabel.format(point.date)}',
                  TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.textPrimary,
                  ),
                );
              }).toList(),
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: maxY / 4,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: tokens.border.withValues(alpha: 0.45)),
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
                reservedSize: 44,
                getTitlesWidget: (value, _) =>
                    Text(_compactCurrency(value), style: _axisLabel(tokens)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                getTitlesWidget: (value, _) {
                  final idx = value.toInt();
                  if (idx < 0 || idx >= points.length || idx % step != 0) {
                    return const Text('');
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _dayLabel.format(points[idx].date),
                      style: _axisLabel(tokens),
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (final s in baseSpots) FlSpot(s.x, s.y * progress)],
              isCurved: true,
              curveSmoothness: 0.35,
              color: tokens.primary,
              barWidth: 2.5,
              isStrokeCapRound: true,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: tokens.primary.withValues(alpha: 0.10),
              ),
            ),
          ],
        ),
        duration: chartAnimationDuration,
        curve: chartAnimationCurve,
      ),
    );
  }
}

/// Average order value trend. Days without orders are skipped (no spots),
/// so the line only exists where there was trading.
class AvgOrderValueChart extends StatelessWidget {
  const AvgOrderValueChart({super.key, required this.points});

  final List<DailyPoint> points;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final baseSpots = <FlSpot>[];
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      if (p.orders > 0) {
        baseSpots.add(FlSpot(i.toDouble(), p.cents / p.orders / 100));
      }
    }
    final maxY = baseSpots.isEmpty
        ? 10.0
        : math.max(10.0, baseSpots.map((s) => s.y).reduce(math.max) * 1.25);

    return ChartEntrance(
      builder: (progress) => LineChart(
        LineChartData(
          minY: 0,
          maxY: maxY,
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => tokens.surfaceAlt,
              tooltipBorder: BorderSide(color: tokens.border),
              getTooltipItems: (spots) => spots.map((spot) {
                final p = points[spot.x.toInt()];
                final aov = p.cents / p.orders;
                return LineTooltipItem(
                  '${CurrencyUtils.format(aov.round())}\n${_dayLabel.format(p.date)}',
                  TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.textPrimary,
                  ),
                );
              }).toList(),
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: maxY / 4,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: tokens.border.withValues(alpha: 0.45)),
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
                reservedSize: 44,
                getTitlesWidget: (value, _) =>
                    Text(_compactCurrency(value), style: _axisLabel(tokens)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                getTitlesWidget: (value, _) {
                  final idx = value.toInt();
                  if (idx < 0 || idx >= points.length) return const Text('');
                  final step = points.length > 14 ? 5 : 1;
                  if (idx % step != 0) return const Text('');
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _dayLabel.format(points[idx].date),
                      style: _axisLabel(tokens),
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (final s in baseSpots) FlSpot(s.x, s.y * progress)],
              isCurved: true,
              curveSmoothness: 0.35,
              color: tokens.info,
              barWidth: 2.5,
              isStrokeCapRound: true,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: tokens.info.withValues(alpha: 0.10),
              ),
            ),
          ],
        ),
        duration: chartAnimationDuration,
        curve: chartAnimationCurve,
      ),
    );
  }
}

/// Simple vertical bars for a handful of labelled categories. The largest
/// bar is solid brand color; the rest are quiet. Pass [colors] to override
/// per-bar colors (expiry windows).
class CategoryBarChart extends StatelessWidget {
  const CategoryBarChart({
    super.key,
    required this.labels,
    required this.values,
    required this.tooltipPrefix,
    this.colors,
    this.tooltipSuffix = '',
    this.currencyAxis = false,
  });

  final List<String> labels;
  final List<double> values;
  final List<Color>? colors;
  final String Function(double value) tooltipPrefix;
  final String tooltipSuffix;
  final bool currencyAxis;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final maxValue = values.isEmpty ? 0.0 : values.reduce(math.max);
    final maxY = maxValue <= 0 ? 10.0 : maxValue * 1.2;
    final maxIndex = values.indexOf(maxValue);
    final barWidth = labels.length <= 4 ? 30.0 : 22.0;

    return ChartEntrance(
      builder: (progress) => BarChart(
        BarChartData(
          alignment: BarChartAlignment.spaceAround,
          maxY: maxY,
          minY: 0,
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => tokens.surfaceAlt,
              tooltipBorder: BorderSide(color: tokens.border),
              getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                '${labels[group.x.toInt()]}\n'
                '${tooltipPrefix(values[group.x.toInt()])}$tooltipSuffix',
                TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: tokens.textPrimary,
                ),
              ),
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: maxY / 4,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: tokens.border.withValues(alpha: 0.45)),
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
                reservedSize: 44,
                getTitlesWidget: (value, _) => Text(
                  currencyAxis ? _compactCurrency(value) : '${value.toInt()}',
                  style: _axisLabel(tokens),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                getTitlesWidget: (value, _) {
                  final idx = value.toInt();
                  if (idx < 0 || idx >= labels.length) return const Text('');
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(labels[idx], style: _axisLabel(tokens)),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < labels.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: values[i] * progress,
                    width: barWidth,
                    color: colors != null
                        ? colors![i]
                        : (i == maxIndex
                              ? tokens.primary
                              : tokens.primary.withValues(alpha: 0.30)),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(5),
                    ),
                  ),
                ],
              ),
          ],
        ),
        duration: chartAnimationDuration,
        curve: chartAnimationCurve,
      ),
    );
  }
}

/// Orders per day bars over the selected range.
class DailyOrdersChart extends StatelessWidget {
  const DailyOrdersChart({super.key, required this.points});

  final List<DailyPoint> points;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final maxOrders = points.isEmpty
        ? 0
        : points.map((p) => p.orders).reduce(math.max);
    final maxY = maxOrders <= 0 ? 10.0 : maxOrders * 1.25;
    final lastIndex = points.length - 1;
    final step = points.length > 90
        ? 30
        : points.length > 30
        ? 10
        : points.length > 14
        ? 5
        : 1;

    return ChartEntrance(
      builder: (progress) => BarChart(
        BarChartData(
          maxY: maxY,
          minY: 0,
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => tokens.surfaceAlt,
              tooltipBorder: BorderSide(color: tokens.border),
              getTooltipItem: (group, _, rod, _) {
                final point = points[group.x.toInt()];
                return BarTooltipItem(
                  '${point.orders} orders\n${_dayLabel.format(point.date)}',
                  TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.textPrimary,
                  ),
                );
              },
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: maxY / 4,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: tokens.border.withValues(alpha: 0.45)),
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
                getTitlesWidget: (value, _) =>
                    Text('${value.toInt()}', style: _axisLabel(tokens)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                getTitlesWidget: (value, _) {
                  final idx = value.toInt();
                  if (idx < 0 || idx >= points.length || idx % step != 0) {
                    return const Text('');
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _dayLabel.format(points[idx].date),
                      style: _axisLabel(tokens),
                    ),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < points.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: points[i].orders.toDouble() * progress,
                    width: points.length > 30 ? 6 : 14,
                    color: i == lastIndex
                        ? tokens.primary
                        : tokens.primary.withValues(alpha: 0.30),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(3),
                    ),
                  ),
                ],
              ),
          ],
        ),
        duration: chartAnimationDuration,
        curve: chartAnimationCurve,
      ),
    );
  }
}

/// One donut slice.
class DonutSlice {
  const DonutSlice(this.label, this.value, this.color, this.valueText);

  final String label;
  final double value;
  final Color color;
  final String valueText;
}

/// Donut with a centred headline figure and an external legend list.
class AnalyticsDonut extends StatelessWidget {
  const AnalyticsDonut({
    super.key,
    required this.slices,
    required this.centerValue,
    required this.centerLabel,
  });

  final List<DonutSlice> slices;
  final String centerValue;
  final String centerLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final total = slices.fold<double>(0, (sum, s) => sum + s.value);

    return Row(
      children: [
        SizedBox(
          width: 168,
          height: 168,
          child: total <= 0
              ? Center(
                  child: Text(
                    'No data',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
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
                        centerSpaceRadius: 54,
                        startDegreeOffset: -90,
                        sections: [
                          for (final s in slices.where((s) => s.value > 0))
                            PieChartSectionData(
                              value: s.value,
                              color: s.color,
                              radius: 24,
                              showTitle: false,
                            ),
                        ],
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          centerValue,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                            letterSpacing: -0.4,
                          ),
                        ),
                        Text(
                          centerLabel,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 10.5,
                            color: tokens.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final s in slices) ...[
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: s.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12.5,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                    Text(
                      total > 0 ? '${(s.value / total * 100).round()}%' : '—',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Text(
                    s.valueText,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11,
                      color: tokens.textMuted,
                    ),
                  ),
                ),
                const SizedBox(height: 9),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One row of [ShareBars].
class ShareBarRow {
  const ShareBarRow(this.label, this.fraction, this.valueText, {this.color});

  final String label;
  final double fraction;
  final String valueText;
  final Color? color;
}

/// Minimal horizontal proportion bars (bestsellers, top customers, …).
/// [rows] fractions should already be scaled to the largest row = 1.0.
class ShareBars extends StatelessWidget {
  const ShareBars({super.key, required this.rows});

  final List<ShareBarRow> rows;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  rows[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: tokens.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                rows[i].valueText,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Container(
              height: 6,
              color: tokens.surfaceAlt,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: rows[i].fraction.clamp(0.0, 1.0)),
                duration: chartAnimationDuration,
                curve: chartAnimationCurve,
                builder: (context, value, child) => FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: value.clamp(0.0, 1.0),
                  child: child,
                ),
                child: Container(color: rows[i].color ?? tokens.primary),
              ),
            ),
          ),
          SizedBox(height: i == rows.length - 1 ? 0 : 13),
        ],
      ],
    );
  }
}
