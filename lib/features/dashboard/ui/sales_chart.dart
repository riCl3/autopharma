import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/chart_animation.dart';
import 'package:autopharma/features/dashboard/data/dashboard_repository.dart';

/// Daily revenue bars. Flat (no card of its own — the parent owns the
/// surface), one brand color: today is solid, past days are quiet.
class SalesChart extends StatelessWidget {
  final List<DailySale> daily;

  const SalesChart({super.key, required this.daily});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final mutedStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 10,
      color: tokens.textMuted,
    );

    final maxValue = daily.isEmpty
        ? 0.0
        : daily.map((d) => d.cents / 100).reduce((a, b) => a > b ? a : b);
    final maxY = maxValue <= 0 ? 10.0 : maxValue * 1.2;
    final lastIndex = daily.length - 1;

    return ChartEntrance(
      builder: (progress) => BarChart(
        BarChartData(
          maxY: maxY,
          barTouchData: BarTouchData(
            enabled: true,
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => tokens.surfaceAlt,
              tooltipBorder: BorderSide(color: tokens.border),
              getTooltipItem: (group, _, rod, _) {
                final day = daily[group.x.toInt()];
                return BarTooltipItem(
                  '${CurrencyUtils.format(day.cents)}\n${_shortDay(day.date)}',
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
          titlesData: FlTitlesData(
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                getTitlesWidget: (value, _) {
                  final idx = value.toInt();
                  if (idx < 0 || idx >= daily.length) return const Text('');
                  // On dense ranges only label every few bars to avoid clutter.
                  final step = daily.length > 14
                      ? 5
                      : daily.length > 7
                      ? 2
                      : 1;
                  if (idx % step != 0 && idx != lastIndex) {
                    return const Text('');
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_shortDay(daily[idx].date), style: mutedStyle),
                  );
                },
              ),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 44,
                getTitlesWidget: (value, _) =>
                    Text('\$${value.toInt()}', style: mutedStyle),
              ),
            ),
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
          ),
          borderData: FlBorderData(show: false),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: maxY / 4,
            getDrawingHorizontalLine: (_) => FlLine(
              color: tokens.border.withValues(alpha: 0.6),
              strokeWidth: 1,
            ),
          ),
          barGroups: [
            for (var i = 0; i < daily.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: daily[i].cents / 100 * progress,
                    width: daily.length > 14 ? 10 : 18,
                    color: i == lastIndex
                        ? tokens.primary
                        : tokens.primary.withValues(alpha: 0.28),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(4),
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

  String _shortDay(DateTime d) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[d.weekday - 1];
  }
}
