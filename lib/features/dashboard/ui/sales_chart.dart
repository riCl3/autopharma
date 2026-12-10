import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:autopharma/features/dashboard/data/dashboard_repository.dart';

/// Daily sales bar chart using fl_chart. Zero business logic here.
class SalesChart extends StatelessWidget {
  final List<DailySale> daily;

  const SalesChart({super.key, required this.daily});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spots = daily.asMap().entries.map((e) => FlSpot(e.key.toDouble(), e.value.cents / 100)).toList();
    final max = spots.isEmpty ? 10 : (spots.map((s) => s.y).reduce((a, b) => a > b ? a : b));

    return AspectRatio(
      aspectRatio: 1.7,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sales Trend (7 days)', style: theme.textTheme.titleLarge),
              const SizedBox(height: 16),
              Expanded(
                child: BarChart(
                  BarChartData(
                    maxY: max * 1.25,
                    barTouchData: BarTouchData(enabled: false),
                    titlesData: FlTitlesData(
                      show: true,
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 24,
                          getTitlesWidget: (value, meta) {
                            final idx = value.toInt();
                            if (idx < 0 || idx >= daily.length) return const Text('');
                            return Text(_shortDay(daily[idx].date), style: const TextStyle(fontSize: 10));
                          },
                        ),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 36,
                          getTitlesWidget: (value, meta) => Text('\$${value.toInt()}', style: const TextStyle(fontSize: 10)),
                        ),
                      ),
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    ),
                    borderData: FlBorderData(show: false),
                    gridData: const FlGridData(show: false),
                    barGroups: spots.asMap().entries.map((e) {
                      return BarChartGroupData(
                        x: e.key,
                        barRods: [
                          BarChartRodData(
                            toY: e.value.y,
                            color: theme.colorScheme.primary,
                            width: 16,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _shortDay(DateTime d) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[d.weekday - 1];
  }
}
