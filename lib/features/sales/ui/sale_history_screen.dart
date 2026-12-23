import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/empty_state.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';

enum _SaleFilter { all, completed, cancelled, due }

/// Sales history (plan SA7): search by invoice number, filter by status
/// or outstanding due; tap a sale for detail/reprint/return/cancel.
class SaleHistoryScreen extends ConsumerStatefulWidget {
  const SaleHistoryScreen({super.key});

  @override
  ConsumerState<SaleHistoryScreen> createState() => _SaleHistoryScreenState();
}

class _SaleHistoryScreenState extends ConsumerState<SaleHistoryScreen> {
  String _query = '';
  _SaleFilter _filter = _SaleFilter.all;

  bool _matches(Sale s) {
    final matchesQuery =
        _query.isEmpty ||
        (s.invoiceNo?.toLowerCase().contains(_query.toLowerCase()) ?? false) ||
        s.id.toLowerCase().contains(_query.toLowerCase());
    final matchesFilter = switch (_filter) {
      _SaleFilter.all => true,
      _SaleFilter.completed => s.status == 'completed',
      _SaleFilter.cancelled => s.status == 'cancelled',
      _SaleFilter.due => s.dueCents > 0 && s.status == 'completed',
    };
    return matchesQuery && matchesFilter;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final salesAsync = ref.watch(saleNotifierProvider);

    return salesAsync.when(
      data: (state) {
        final sales = state.sales.where(_matches).toList();
        return AppScaffold(
          title: 'Sales History',
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    labelText: 'Search invoice no.',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final filter in _SaleFilter.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(switch (filter) {
                            _SaleFilter.all => 'All',
                            _SaleFilter.completed => 'Completed',
                            _SaleFilter.cancelled => 'Cancelled',
                            _SaleFilter.due => 'With due',
                          }),
                          selected: _filter == filter,
                          onSelected: (_) => setState(() => _filter = filter),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: sales.isEmpty
                    ? const EmptyState(
                        icon: Icons.receipt_outlined,
                        title: 'No sales yet',
                        subtitle:
                            'Complete a sale from the Point of Sale screen.',
                      )
                    : ListView.builder(
                        itemCount: sales.length,
                        itemBuilder: (_, i) {
                          final s = sales[i];
                          final cancelled = s.status == 'cancelled';
                          return ListTile(
                            title: Text(
                              s.invoiceNo ?? 'Sale ${s.id.substring(0, 8)}',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                decoration: cancelled
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            subtitle: Text(
                              '${CurrencyUtils.format(s.totalCents)}  •  '
                              '${saleDate(s.saleDate)}'
                              '${s.dueCents > 0 && !cancelled ? ' · Due ${CurrencyUtils.format(s.dueCents)}' : ''}'
                              '${cancelled ? ' · Cancelled' : ''}',
                              style: TextStyle(
                                color: s.dueCents > 0 && !cancelled
                                    ? tokens.warning
                                    : null,
                              ),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => context.push('/sales/detail/${s.id}'),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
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
