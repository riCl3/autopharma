import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_card.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/app_stat_card.dart';
import 'package:autopharma/core/widgets/section_header.dart';
import 'package:autopharma/features/purchases/domain/purchase_notifier.dart';
import 'package:autopharma/features/suppliers/data/supplier_repository.dart';
import 'package:autopharma/features/suppliers/domain/supplier_draft.dart';
import 'package:autopharma/features/suppliers/domain/supplier_notifier.dart';
import 'package:autopharma/features/suppliers/ui/supplier_payment_dialog.dart';

/// Supplier profile (plan S4): outstanding summary, payment history and
/// running ledger. Purchase history joins this screen in P4.
class SupplierProfileScreen extends ConsumerWidget {
  final String supplierId;

  const SupplierProfileScreen({super.key, required this.supplierId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final suppliersAsync = ref.watch(supplierNotifierProvider);
    final supplier = suppliersAsync.value
        ?.where((s) => s.id == supplierId)
        .firstOrNull;

    if (suppliersAsync.isLoading && supplier == null) {
      return const AppScaffold(
        title: 'Supplier',
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (supplier == null) {
      return const AppScaffold(
        title: 'Supplier',
        body: Center(child: Text('Supplier not found')),
      );
    }

    final notifier = ref.read(supplierNotifierProvider.notifier);
    return AppScaffold(
      title: supplier.name,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            [
              if (supplier.contactPerson != null) supplier.contactPerson!,
              if (supplier.phone != null) supplier.phone!,
              if (supplier.gstin != null) 'GSTIN ${supplier.gstin}',
              if (!supplier.isActive) 'Inactive',
            ].join(' · '),
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              color: tokens.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          FutureBuilder<SupplierBalance>(
            future: notifier.getBalance(supplier.id),
            builder: (context, snapshot) {
              final balance = snapshot.data;
              if (balance == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: AppStatCard(
                          label: balance.isAdvance
                              ? 'Advance with supplier'
                              : 'Outstanding',
                          value: CurrencyUtils.format(
                            balance.outstandingCents.abs(),
                          ),
                          icon: Icons.account_balance_wallet_outlined,
                          accentColor: balance.isOverCreditLimit
                              ? tokens.danger
                              : tokens.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AppStatCard(
                          label: balance.creditLimitCents == null
                              ? 'Credit limit'
                              : balance.isOverCreditLimit
                              ? 'Over credit limit by'
                              : 'Available credit',
                          value: balance.creditLimitCents == null
                              ? 'No limit'
                              : CurrencyUtils.format(
                                  balance.isOverCreditLimit
                                      ? balance.outstandingCents -
                                            balance.creditLimitCents!
                                      : balance.availableCreditCents!,
                                ),
                          icon: Icons.credit_card_outlined,
                          accentColor: balance.isOverCreditLimit
                              ? tokens.danger
                              : tokens.info,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _moneyRow(
                          context,
                          'Opening balance',
                          balance.openingCents,
                        ),
                        _moneyRow(
                          context,
                          'Purchases',
                          balance.purchasesCents,
                        ),
                        _moneyRow(
                          context,
                          'Payments made',
                          -balance.paymentsCents,
                        ),
                        _moneyRow(
                          context,
                          'Purchase returns',
                          -balance.returnsCents,
                        ),
                        const Divider(height: 24),
                        _moneyRow(
                          context,
                          balance.isAdvance ? 'Advance held' : 'Outstanding',
                          balance.outstandingCents,
                          bold: true,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  text: 'Record Payment',
                  icon: Icons.payments_outlined,
                  onPressed: () => showSupplierPaymentDialog(
                    context,
                    supplierId: supplier.id,
                    supplierName: supplier.name,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppButton(
                  text: 'Edit Supplier',
                  icon: Icons.edit_outlined,
                  outlined: true,
                  onPressed: () =>
                      context.push('/suppliers/${supplier.id}/edit'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          const AppSectionHeader(
            title: 'Purchase history',
            subtitle: 'Invoices from this supplier',
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<Purchase>>(
            future: ref
                .watch(purchaseRepositoryProvider)
                .getPurchases(supplierId: supplier.id),
            builder: (context, snapshot) {
              final purchases = snapshot.data ?? const <Purchase>[];
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (purchases.isEmpty) {
                return Text(
                  'No purchases recorded for this supplier yet.',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12.5,
                    color: tokens.textMuted,
                  ),
                );
              }
              return AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < purchases.length; i++) ...[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          purchases[i].docNumber,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${dates.DateUtils.display(purchases[i].invoiceDate)}'
                          '${purchases[i].invoiceNo != null ? ' · Inv ${purchases[i].invoiceNo}' : ''}',
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              CurrencyUtils.format(purchases[i].totalCents),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              purchases[i].totalCents > purchases[i].paidCents
                                  ? 'Due ${CurrencyUtils.format(purchases[i].totalCents - purchases[i].paidCents)}'
                                  : 'Paid',
                              style: TextStyle(
                                fontSize: 11,
                                color:
                                    purchases[i].totalCents >
                                        purchases[i].paidCents
                                    ? tokens.warning
                                    : tokens.success,
                              ),
                            ),
                          ],
                        ),
                        onTap: () =>
                            context.push('/purchases/${purchases[i].id}'),
                      ),
                      if (i != purchases.length - 1)
                        Divider(height: 1, color: tokens.border),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 24),
          const AppSectionHeader(
            title: 'Payment history',
            subtitle: 'Most recent first',
          ),
          const SizedBox(height: 10),
          FutureBuilder(
            future: notifier.getPayments(supplier.id),
            builder: (context, snapshot) {
              final payments = snapshot.data ?? const [];
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (payments.isEmpty) {
                return Text(
                  'No payments recorded yet.',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12.5,
                    color: tokens.textMuted,
                  ),
                );
              }
              return AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < payments.length; i++) ...[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          CurrencyUtils.format(payments[i].amountCents),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${dates.DateUtils.display(payments[i].date)} · '
                          '${SupplierPaymentModes.label(payments[i].mode)}'
                          '${payments[i].reference != null ? ' · ${payments[i].reference}' : ''}'
                          '${payments[i].note != null ? ' · ${payments[i].note}' : ''}',
                        ),
                      ),
                      if (i != payments.length - 1)
                        Divider(height: 1, color: tokens.border),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 24),
          const AppSectionHeader(
            title: 'Ledger',
            subtitle: 'Running balance owed to the supplier',
          ),
          const SizedBox(height: 10),
          FutureBuilder(
            future: notifier.getLedger(supplier.id),
            builder: (context, snapshot) {
              final entries = snapshot.data ?? const <SupplierLedgerEntry>[];
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (entries.isEmpty) {
                return Text(
                  'No ledger entries yet.',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12.5,
                    color: tokens.textMuted,
                  ),
                );
              }
              return AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < entries.length; i++) ...[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(entries[i].label),
                        subtitle: Text(
                          dates.DateUtils.display(entries[i].date),
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${entries[i].deltaCents >= 0 ? '+' : ''}'
                              '${CurrencyUtils.format(entries[i].deltaCents)}',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontWeight: FontWeight.w600,
                                color: entries[i].deltaCents >= 0
                                    ? tokens.danger
                                    : tokens.success,
                                fontSize: 12.5,
                              ),
                            ),
                            Text(
                              'Bal ${CurrencyUtils.format(entries[i].balanceCents)}',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11,
                                color: tokens.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (i != entries.length - 1)
                        Divider(height: 1, color: tokens.border),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _moneyRow(
    BuildContext context,
    String label,
    int cents, {
    bool bold = false,
  }) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              color: bold ? tokens.textPrimary : tokens.textSecondary,
            ),
          ),
          Text(
            CurrencyUtils.format(cents),
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: tokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
