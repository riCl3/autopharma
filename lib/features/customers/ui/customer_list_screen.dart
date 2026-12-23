import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/empty_state.dart';
import 'package:autopharma/features/customers/data/customer_repository.dart';
import 'package:autopharma/features/customers/domain/customer_notifier.dart';

enum _CustomerFilter { all, withDue, withCredit }

class CustomerListScreen extends ConsumerStatefulWidget {
  const CustomerListScreen({super.key});

  @override
  ConsumerState<CustomerListScreen> createState() => _CustomerListScreenState();
}

class _CustomerListScreenState extends ConsumerState<CustomerListScreen> {
  String _query = '';
  _CustomerFilter _filter = _CustomerFilter.all;

  bool _matchesSearch(Customer c) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return c.name.toLowerCase().contains(q) ||
        (c.phone?.toLowerCase().contains(q) ?? false) ||
        (c.gstin?.toLowerCase().contains(q) ?? false);
  }

  bool _matchesFilter(CustomerBalance? balance) {
    return switch (_filter) {
      _CustomerFilter.all => true,
      _CustomerFilter.withDue => (balance?.outstandingCents ?? 0) > 0,
      _CustomerFilter.withCredit => balance?.isCredit ?? false,
    };
  }

  @override
  Widget build(BuildContext context) {
    final customers = ref.watch(customerNotifierProvider);

    return customers.when(
      data: (list) {
        final visible = list.where(_matchesSearch).toList(growable: false);
        return AppScaffold(
          title: 'Customers',
          floatingActionButton: AppButton(
            text: 'Add Customer',
            icon: Icons.person_add,
            onPressed: () => context.push('/customers/form'),
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    labelText: 'Search name, phone or GSTIN',
                    prefixIcon: Icon(Icons.search),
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
                    for (final filter in _CustomerFilter.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(switch (filter) {
                            _CustomerFilter.all => 'All',
                            _CustomerFilter.withDue => 'With due',
                            _CustomerFilter.withCredit => 'Credit balance',
                          }),
                          selected: _filter == filter,
                          onSelected: (_) => setState(() => _filter = filter),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: visible.isEmpty
                    ? const EmptyState(
                        icon: Icons.people_outline,
                        title: 'No customers',
                        subtitle:
                            'Add customers to track dues, credits and invoices.',
                      )
                    : ListView.builder(
                        itemCount: visible.length,
                        itemBuilder: (_, i) {
                          final c = visible[i];
                          return FutureBuilder<CustomerBalance>(
                            future: ref
                                .read(customerNotifierProvider.notifier)
                                .getBalance(c.id),
                            builder: (context, snapshot) {
                              final balance = snapshot.data;
                              if (!_matchesFilter(balance)) {
                                return const SizedBox.shrink();
                              }
                              return ListTile(
                                leading: CircleAvatar(
                                  child: Text(
                                    c.name.isNotEmpty
                                        ? c.name[0].toUpperCase()
                                        : '?',
                                  ),
                                ),
                                title: Text(
                                  c.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  [
                                    if (c.phone != null && c.phone!.isNotEmpty)
                                      c.phone!,
                                    if (c.gstin != null && c.gstin!.isNotEmpty)
                                      'GSTIN ${c.gstin}',
                                  ].join(' · '),
                                ),
                                trailing: _CustomerBalanceChip(balance: balance),
                                onTap: () => context.push('/customers/${c.id}'),
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
      loading: () => const AppScaffold(
        title: 'Customers',
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => AppScaffold(
        title: 'Customers',
        body: Center(child: Text('Error: $e')),
      ),
    );
  }
}

class _CustomerBalanceChip extends StatelessWidget {
  const _CustomerBalanceChip({required this.balance});

  final CustomerBalance? balance;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bal = balance;
    if (bal == null) return const SizedBox.shrink();
    final outstanding = bal.outstandingCents;
    final (label, color) = bal.isCredit
        ? ('Credit ${CurrencyUtils.format(-outstanding)}', tokens.success)
        : outstanding > 0
        ? ('Due ${CurrencyUtils.format(outstanding)}', tokens.warning)
        : ('Settled', tokens.textSecondary);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
