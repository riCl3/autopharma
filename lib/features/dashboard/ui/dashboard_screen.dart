import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_card.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/features/dashboard/domain/dashboard_notifier.dart';
import 'package:autopharma/features/dashboard/ui/sales_chart.dart';

/// Dashboard: key stats + sales trend chart + quick actions.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(dashboardNotifierProvider).when(
      data: (view) => AppScaffold(
        title: 'Dashboard',
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Row(
              children: [
                _StatCard(title: 'Total Medicines', value: '${view.stats.totalMedicines}', icon: Icons.medication, color: Colors.blue),
                const SizedBox(width: 10),
                _StatCard(title: 'Low Stock', value: '${view.stats.lowStockCount}', icon: Icons.warning, color: Colors.orange),
                const SizedBox(width: 10),
                _StatCard(title: 'Total Sales', value: '${view.stats.totalSalesCount}', icon: Icons.receipt, color: Colors.green),
                const SizedBox(width: 10),
                _StatCard(title: 'Revenue', value: CurrencyUtils.format(view.stats.totalRevenueCents), icon: Icons.attach_money, color: Colors.teal),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _StatCard(title: 'Today', value: CurrencyUtils.format(view.stats.todayRevenueCents), icon: Icons.today, color: Colors.purple),
                const SizedBox(width: 10),
                const Expanded(child: SizedBox.shrink()),
              ],
            ),
            const SizedBox(height: 20),
            AppCard(child: SalesChart(daily: view.daily)),
            const SizedBox(height: 20),
            Text('Quick actions', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    text: 'Point of Sale',
                    icon: Icons.point_of_sale,
                    onPressed: () => context.push('/sales'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppButton(
                    text: 'Inventory',
                    icon: Icons.inventory,
                    onPressed: () => context.push('/inventory'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    text: 'Customers',
                    icon: Icons.people,
                    onPressed: () => context.push('/customers'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(onPressed: () {}, child: const Text('Reports')),
                ),
              ],
            ),
          ],
        ),
      ),
      loading: () => const AppScaffold(
        title: 'Dashboard',
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => AppScaffold(
        title: 'Dashboard',
        body: Center(child: Text('Error: $e')),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _StatCard({required this.title, required this.value, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 20),
                const Spacer(),
              ],
            ),
            const SizedBox(height: 8),
            Text(title, style: const TextStyle(fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}
