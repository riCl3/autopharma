import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/empty_state.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/employees/ui/permission_guard.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/purchases/domain/purchase_notifier.dart';
import 'package:autopharma/features/purchases/ui/purchase_order_dialog.dart';
import 'package:autopharma/features/purchases/ui/purchase_payment_dialog.dart';
import 'package:autopharma/features/suppliers/domain/supplier_notifier.dart';

/// Purchases hub (plan P4): history, purchase orders, pending payments.
class PurchasesPage extends ConsumerStatefulWidget {
  const PurchasesPage({super.key});

  @override
  ConsumerState<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends ConsumerState<PurchasesPage> {
  String? _supplierFilter;
  bool _unpaidOnly = false;

  @override
  Widget build(BuildContext context) {
    return PermissionGuard(
      permission: AppPermission.purchase,
      featureName: 'Purchases',
      child: DefaultTabController(
      length: 3,
      child: AppScaffold(
        title: 'Purchases',
        body: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(text: 'Purchases'),
                Tab(text: 'Orders'),
                Tab(text: 'Pending payments'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildPurchasesTab(context),
                  _buildOrdersTab(context),
                  _buildPendingTab(context),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: AppButton(
          text: 'New Purchase',
          icon: Icons.add_shopping_cart,
          onPressed: () => context.push('/purchases/new'),
        ),
      ),
    ),
    );
  }

  Widget _buildPurchasesTab(BuildContext context) {
    final tokens = context.tokens;
    final suppliers = ref.watch(supplierNotifierProvider).value ?? const [];
    final names = {for (final s in suppliers) s.id: s.name};
    final purchasesAsync = ref.watch(purchaseNotifierProvider);

    return purchasesAsync.when(
      data: (all) {
        var visible = all;
        if (_supplierFilter != null) {
          visible = visible
              .where((p) => p.supplierId == _supplierFilter)
              .toList();
        }
        if (_unpaidOnly) {
          visible = visible.where((p) => p.totalCents > p.paidCents).toList();
        }
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _supplierFilter,
                      decoration: const InputDecoration(
                        labelText: 'Supplier',
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('All suppliers'),
                        ),
                        for (final s in suppliers)
                          DropdownMenuItem(value: s.id, child: Text(s.name)),
                      ],
                      onChanged: (v) => setState(() => _supplierFilter = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilterChip(
                    label: const Text('Unpaid only'),
                    selected: _unpaidOnly,
                    onSelected: (v) => setState(() => _unpaidOnly = v),
                  ),
                ],
              ),
            ),
            Expanded(
              child: visible.isEmpty
                  ? const EmptyState(
                      icon: Icons.shopping_cart_outlined,
                      title: 'No purchases',
                      subtitle: 'Record a purchase to receive stock.',
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final p = visible[i];
                        final due = p.totalCents - p.paidCents;
                        return ListTile(
                          title: Text(
                            '${p.docNumber} · ${names[p.supplierId] ?? 'Unknown supplier'}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${dates.DateUtils.display(p.invoiceDate)}'
                            '${p.invoiceNo != null ? ' · Inv ${p.invoiceNo}' : ''}'
                            '${p.dueDate != null ? ' · Due ${dates.DateUtils.display(p.dueDate!)}' : ''}',
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                CurrencyUtils.format(p.totalCents),
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              Text(
                                due > 0
                                    ? 'Due ${CurrencyUtils.format(due)}'
                                    : 'Paid',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: due > 0
                                      ? tokens.warning
                                      : tokens.success,
                                ),
                              ),
                            ],
                          ),
                          onTap: () => context.push('/purchases/${p.id}'),
                        );
                      },
                    ),
            ),
          ],
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
    );
  }

  Widget _buildOrdersTab(BuildContext context) {
    final tokens = context.tokens;
    final repo = ref.watch(purchaseRepositoryProvider);
    final suppliers = ref.watch(supplierNotifierProvider).value ?? const [];
    final names = {for (final s in suppliers) s.id: s.name};

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('New order'),
              onPressed: () => showPurchaseOrderDialog(context),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<PurchaseOrder>>(
            future: repo.getPurchaseOrders(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              final orders = snapshot.data ?? const <PurchaseOrder>[];
              if (orders.isEmpty) {
                return const EmptyState(
                  icon: Icons.assignment_outlined,
                  title: 'No purchase orders',
                  subtitle: 'Create an order, then receive stock against it.',
                );
              }
              return ListView.builder(
                itemCount: orders.length,
                itemBuilder: (context, i) {
                  final order = orders[i];
                  return FutureBuilder<List<PurchaseOrderItem>>(
                    future: repo.getPurchaseOrderItems(order.id),
                    builder: (context, itemSnapshot) {
                      final items = itemSnapshot.data ?? const [];
                      final ordered = items.fold<int>(
                        0,
                        (s, it) => s + it.quantity,
                      );
                      final received = items.fold<int>(
                        0,
                        (s, it) => s + it.receivedQuantity,
                      );
                      return ListTile(
                        title: Text(
                          '${order.docNumber} · ${names[order.supplierId] ?? 'Unknown supplier'}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${dates.DateUtils.display(order.orderDate)}'
                          '${order.expectedDate != null ? ' · Expected ${dates.DateUtils.display(order.expectedDate!)}' : ''}'
                          ' · $received of $ordered received',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                order.status.replaceAll('_', ' '),
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.primary,
                                ),
                              ),
                            ),
                            if (order.status != 'received' &&
                                order.status != 'cancelled') ...[
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: () => context.push(
                                  '/purchases/new?poId=${order.id}',
                                ),
                                child: const Text('Receive'),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildPendingTab(BuildContext context) {
    final tokens = context.tokens;
    final repo = ref.watch(purchaseRepositoryProvider);

    String ageing(PendingPurchase pending) {
      final dueDate = pending.purchase.dueDate;
      if (dueDate == null) return 'No due date';
      final days = dates.DateUtils.startOfDay(
        DateTime.now(),
      ).difference(dates.DateUtils.startOfDay(dueDate)).inDays;
      if (days > 0) return 'Overdue ${days}d';
      if (days == 0) return 'Due today';
      return 'Due in ${-days}d';
    }

    return FutureBuilder<List<PendingPurchase>>(
      future: repo.getPendingPurchases(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final pending = snapshot.data ?? const <PendingPurchase>[];
        // Refresh when the purchase list invalidates.
        ref.watch(purchaseNotifierProvider);
        if (pending.isEmpty) {
          return const EmptyState(
            icon: Icons.check_circle_outline,
            title: 'Nothing pending',
            subtitle: 'All purchases are fully paid.',
          );
        }
        final totalDue = pending.fold<int>(0, (s, p) => s + p.dueCents);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${pending.length} pending · Total due ${CurrencyUtils.format(totalDue)}',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: pending.length,
                itemBuilder: (context, i) {
                  final p = pending[i];
                  final overdue = p.isOverdue;
                  return ListTile(
                    title: Text(
                      '${p.purchase.docNumber} · ${p.supplierName}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${ageing(p)} · Due ${CurrencyUtils.format(p.dueCents)}'
                      '${p.purchase.dueDate != null ? ' (${dates.DateUtils.display(p.purchase.dueDate!)})' : ''}',
                      style: TextStyle(color: overdue ? tokens.danger : null),
                    ),
                    trailing: TextButton(
                      onPressed: () => showPurchasePaymentDialog(
                        context,
                        purchaseId: p.purchase.id,
                        dueCents: p.dueCents,
                      ),
                      child: const Text('Pay'),
                    ),
                    onTap: () => context.push('/purchases/${p.purchase.id}'),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
