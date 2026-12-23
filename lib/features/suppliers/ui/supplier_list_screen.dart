import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/empty_state.dart';
import 'package:autopharma/features/suppliers/data/supplier_repository.dart';
import 'package:autopharma/features/suppliers/domain/supplier_notifier.dart';

enum _SupplierFilter { all, active, inactive, overCredit }

/// Supplier list (plan S3): search, status filters, outstanding and
/// credit-limit chips.
class SupplierListScreen extends ConsumerStatefulWidget {
  const SupplierListScreen({super.key});

  @override
  ConsumerState<SupplierListScreen> createState() => _SupplierListScreenState();
}

class _SupplierListScreenState extends ConsumerState<SupplierListScreen> {
  String _query = '';
  _SupplierFilter _filter = _SupplierFilter.all;

  bool _matchesSearch(Supplier s) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return s.name.toLowerCase().contains(q) ||
        (s.phone?.toLowerCase().contains(q) ?? false) ||
        (s.gstin?.toLowerCase().contains(q) ?? false) ||
        (s.contactPerson?.toLowerCase().contains(q) ?? false);
  }

  bool _matchesFilter(Supplier s, SupplierBalance? balance) {
    return switch (_filter) {
      _SupplierFilter.all => true,
      _SupplierFilter.active => s.isActive,
      _SupplierFilter.inactive => !s.isActive,
      _SupplierFilter.overCredit => balance?.isOverCreditLimit ?? false,
    };
  }

  @override
  Widget build(BuildContext context) {
    final suppliersAsync = ref.watch(supplierNotifierProvider);

    return suppliersAsync.when(
      data: (suppliers) {
        final visible = suppliers.where(_matchesSearch).toList(growable: false);
        return AppScaffold(
          title: 'Suppliers',
          floatingActionButton: AppButton(
            text: 'Add Supplier',
            icon: Icons.person_add,
            onPressed: () => context.push('/suppliers/new'),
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
                    for (final filter in _SupplierFilter.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(switch (filter) {
                            _SupplierFilter.all => 'All',
                            _SupplierFilter.active => 'Active',
                            _SupplierFilter.inactive => 'Inactive',
                            _SupplierFilter.overCredit => 'Over credit limit',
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
                        icon: Icons.business_outlined,
                        title: 'No suppliers',
                        subtitle: 'Add suppliers to track purchases and dues.',
                      )
                    : ListView.builder(
                        itemCount: visible.length,
                        itemBuilder: (context, i) {
                          final supplier = visible[i];
                          return FutureBuilder<SupplierBalance>(
                            future: ref
                                .read(supplierNotifierProvider.notifier)
                                .getBalance(supplier.id),
                            builder: (context, snapshot) {
                              final balance = snapshot.data;
                              if (!_matchesFilter(supplier, balance)) {
                                return const SizedBox.shrink();
                              }
                              return ListTile(
                                leading: CircleAvatar(
                                  child: Text(
                                    supplier.name.isNotEmpty
                                        ? supplier.name[0].toUpperCase()
                                        : '?',
                                  ),
                                ),
                                title: Text(
                                  supplier.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  [
                                    if (supplier.phone != null) supplier.phone!,
                                    if (supplier.gstin != null)
                                      'GSTIN ${supplier.gstin}',
                                  ].join(' · '),
                                ),
                                trailing: _BalanceChip(balance: balance),
                                onTap: () =>
                                    context.push('/suppliers/${supplier.id}'),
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
        title: 'Suppliers',
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => AppScaffold(
        title: 'Suppliers',
        body: Center(child: Text('Error: $e')),
      ),
    );
  }
}

class _BalanceChip extends StatelessWidget {
  const _BalanceChip({required this.balance});

  final SupplierBalance? balance;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final balance = this.balance;
    if (balance == null) return const SizedBox.shrink();
    final outstanding = balance.outstandingCents;
    final (label, color) = balance.isOverCreditLimit
        ? ('Over limit · ${CurrencyUtils.format(outstanding)}', tokens.danger)
        : balance.isAdvance
        ? ('Advance ${CurrencyUtils.format(-outstanding)}', tokens.success)
        : (
            'Due ${CurrencyUtils.format(outstanding)}',
            outstanding > 0 ? tokens.warning : tokens.textSecondary,
          );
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
