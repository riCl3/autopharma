import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/empty_state.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';

/// List of completed sales. Tapping a row opens the detail/invoice view.
class SaleHistoryScreen extends ConsumerWidget {
  const SaleHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final salesAsync = ref.watch(saleNotifierProvider);

    return salesAsync.when(
      data: (state) => AppScaffold(
        title: 'Sales History',
        body: state.sales.isEmpty
            ? const EmptyState(
                icon: Icons.receipt_outlined,
                title: 'No sales yet',
                subtitle: 'Complete a sale from the Point of Sale screen.',
              )
            : ListView.builder(
                itemCount: state.sales.length,
                itemBuilder: (_, i) {
                  final s = state.sales[i];
                  return ListTile(
                    title: Text(
                      'Sale ${s.id.substring(0, 8)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${CurrencyUtils.format(s.totalCents)}  •  ${saleDate(s.saleDate)}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/sales/detail/${s.id}'),
                  );
                },
              ),
      ),
      loading: () => const AppScaffold(
        title: 'Sales History',
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => AppScaffold(
        title: 'Sales History',
        body: Center(child: Text('Error: $e')),
      ),
    );
  }

  String saleDate(DateTime d) {
    final now = DateTime.now();
    final diff = now.difference(d).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return '${d.month}/${d.day}/${d.year}';
  }
}
