import 'package:flutter/material.dart';

import 'package:autopharma/core/widgets/app_stat_card.dart';
import 'package:autopharma/core/widgets/coming_soon_page.dart';

/// Dashboard: placeholder stat cards + module placeholder.
///
/// Data wiring arrives in a later milestone.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: const [
            AppStatCard(
              label: 'Total Medicines',
              value: '—',
              icon: Icons.medication_outlined,
            ),
            AppStatCard(
              label: 'Low Stock',
              value: '—',
              icon: Icons.warning_amber_outlined,
            ),
            AppStatCard(
              label: 'Total Sales',
              value: '—',
              icon: Icons.receipt_long,
            ),
            AppStatCard(
              label: 'Revenue',
              value: '—',
              icon: Icons.attach_money_outlined,
            ),
          ],
        ),
        const SizedBox(height: 24),
        ComingSoonPage(
          title: 'Dashboard',
          description:
              'Live stats, charts and quick actions are coming in a later milestone.',
        ),
      ],
    );
  }
}
