import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/reporting/export_service.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_card.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/app_stat_card.dart';
import 'package:autopharma/core/widgets/section_header.dart';
import 'package:autopharma/features/customers/customer_statement_pdf.dart';
import 'package:autopharma/features/customers/data/customer_repository.dart';
import 'package:autopharma/features/customers/domain/customer_draft.dart';
import 'package:autopharma/features/customers/domain/customer_notifier.dart';
import 'package:autopharma/features/customers/ui/customer_payment_dialog.dart';
import 'package:autopharma/features/prescriptions/domain/prescription_notifier.dart';
import 'package:autopharma/features/prescriptions/ui/prescription_detail_dialog.dart';
import 'package:autopharma/features/prescriptions/ui/prescription_form_dialog.dart';

/// Customer profile: outstanding/credit summary, purchase history,
/// payments, running ledger, and printable/shareable statement.
class CustomerProfileScreen extends ConsumerStatefulWidget {
  final String customerId;

  const CustomerProfileScreen({super.key, required this.customerId});

  @override
  ConsumerState<CustomerProfileScreen> createState() =>
      _CustomerProfileScreenState();
}

class _CustomerProfileScreenState extends ConsumerState<CustomerProfileScreen> {
  bool _busy = false;

  Future<void> _exportStatement(
    Customer customer, {
    required bool share,
  }) async {
    setState(() => _busy = true);
    try {
      final notifier = ref.read(customerNotifierProvider.notifier);
      final balance = await notifier.getBalance(customer.id);
      final ledger = await notifier.getLedger(customer.id);
      final bytes = await buildCustomerStatementPdf(
        customer: customer,
        balance: balance,
        ledger: ledger,
      );
      const exporter = ExportService();
      if (share) {
        await exporter.sharePdf(
          bytes,
          fileName: 'statement_${customer.name}',
        );
      } else {
        await exporter.printPdf(
          bytes,
          name: 'Statement - ${customer.name}',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final customersAsync = ref.watch(customerNotifierProvider);
    final customer = customersAsync.value
        ?.where((c) => c.id == widget.customerId)
        .firstOrNull;

    if (customersAsync.isLoading && customer == null) {
      return const AppScaffold(
        title: 'Customer',
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (customer == null) {
      return const AppScaffold(
        title: 'Customer',
        body: Center(child: Text('Customer not found')),
      );
    }

    final notifier = ref.read(customerNotifierProvider.notifier);
    return AppScaffold(
      title: customer.name,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            [
              if (customer.phone != null) customer.phone!,
              if (customer.email != null) customer.email!,
              if (customer.gstin != null) 'GSTIN ${customer.gstin}',
              if (customer.address != null) customer.address!,
            ].join(' · '),
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              color: tokens.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          FutureBuilder<CustomerBalance>(
            future: notifier.getBalance(customer.id),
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
                          label: balance.isCredit
                              ? 'Credit balance'
                              : 'Outstanding due',
                          value: CurrencyUtils.format(
                            balance.outstandingCents.abs(),
                          ),
                          icon: Icons.account_balance_wallet_outlined,
                          accentColor: balance.isCredit
                              ? tokens.success
                              : balance.outstandingCents > 0
                              ? tokens.warning
                              : tokens.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AppStatCard(
                          label: 'Total purchases',
                          value: CurrencyUtils.format(balance.salesTotalCents),
                          caption: '${balance.billCount} completed bills',
                          icon: Icons.receipt_long_outlined,
                          accentColor: tokens.info,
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
                          'Completed bills',
                          balance.salesTotalCents,
                        ),
                        _moneyRow(
                          context,
                          'Paid at billing',
                          -balance.posPaymentsCents,
                        ),
                        _moneyRow(
                          context,
                          'Credit returns',
                          -balance.creditReturnsCents,
                        ),
                        _moneyRow(
                          context,
                          'Payments received',
                          -balance.paymentsReceivedCents,
                        ),
                        const Divider(height: 24),
                        _moneyRow(
                          context,
                          balance.isCredit ? 'Credit balance' : 'Net due',
                          balance.outstandingCents.abs(),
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
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AppButton(
                text: 'Record Payment',
                icon: Icons.payments_outlined,
                onPressed: _busy
                    ? null
                    : () => showCustomerPaymentDialog(
                        context,
                        customerId: customer.id,
                        customerName: customer.name,
                      ),
              ),
              AppButton(
                text: 'Edit Customer',
                icon: Icons.edit_outlined,
                outlined: true,
                onPressed: _busy
                    ? null
                    : () => context.push('/customers/form/${customer.id}'),
              ),
              AppButton(
                text: _busy ? 'Working…' : 'Print Statement',
                icon: Icons.print_outlined,
                outlined: true,
                onPressed: _busy
                    ? null
                    : () => _exportStatement(customer, share: false),
              ),
              AppButton(
                text: 'Share Statement',
                icon: Icons.share_outlined,
                outlined: true,
                onPressed: _busy
                    ? null
                    : () => _exportStatement(customer, share: true),
              ),
            ],
          ),
          const SizedBox(height: 24),
          const AppSectionHeader(
            title: 'Purchase history',
            subtitle: 'Previous bills for this customer',
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<Sale>>(
            future: notifier.getSales(customer.id),
            builder: (context, snapshot) {
              final sales = snapshot.data ?? const <Sale>[];
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (sales.isEmpty) {
                return Text(
                  'No bills recorded for this customer yet.',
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
                    for (var i = 0; i < sales.length; i++) ...[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          sales[i].invoiceNo ??
                              'Sale ${sales[i].id.substring(0, 8)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            decoration: sales[i].status == 'cancelled'
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        subtitle: Text(
                          '${dates.DateUtils.display(sales[i].saleDate)}'
                          '${sales[i].dueCents > 0 && sales[i].status == 'completed' ? ' · Due ${CurrencyUtils.format(sales[i].dueCents)}' : ''}'
                          '${sales[i].status == 'cancelled' ? ' · Cancelled' : ''}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              CurrencyUtils.format(sales[i].totalCents),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right, size: 18),
                          ],
                        ),
                        onTap: () =>
                            context.push('/sales/detail/${sales[i].id}'),
                      ),
                      if (i != sales.length - 1)
                        Divider(height: 1, color: tokens.border),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 24),
          AppSectionHeader(
            title: 'Prescriptions',
            subtitle: 'Saved prescriptions for this customer',
            trailing: TextButton.icon(
              onPressed: () async {
                final created = await showPrescriptionFormDialog(
                  context,
                  initialCustomerId: customer.id,
                  initialPatientName: customer.name,
                );
                if (created != null && mounted) setState(() {});
              },
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Add Rx'),
            ),
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<Prescription>>(
            future: ref
                .watch(prescriptionRepositoryProvider)
                .getByCustomerId(customer.id),
            builder: (context, snapshot) {
              final rxs = snapshot.data ?? const <Prescription>[];
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (rxs.isEmpty) {
                return Text(
                  'No prescriptions saved for this customer yet.',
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
                    for (var i = 0; i < rxs.length; i++) ...[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${rxs[i].rxNumber} · ${rxs[i].patientName}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${dates.DateUtils.display(rxs[i].rxDate)}'
                          '${rxs[i].doctorName != null ? ' · Dr. ${rxs[i].doctorName}' : ''}'
                          ' · ${rxs[i].verified ? 'Verified' : 'Unverified'}',
                        ),
                        trailing: const Icon(Icons.chevron_right, size: 18),
                        onTap: () => showPrescriptionDetailDialog(
                          context,
                          prescription: rxs[i],
                        ),
                      ),
                      if (i != rxs.length - 1)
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
          FutureBuilder<List<CustomerPayment>>(
            future: notifier.getPayments(customer.id),
            builder: (context, snapshot) {
              final payments = snapshot.data ?? const <CustomerPayment>[];
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (payments.isEmpty) {
                return Text(
                  'No account payments recorded yet.',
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
                          '${CustomerPaymentModes.label(payments[i].mode)}'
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
            subtitle: 'Running balance owed by customer',
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<CustomerLedgerEntry>>(
            future: notifier.getLedger(customer.id),
            builder: (context, snapshot) {
              final entries = snapshot.data ?? const <CustomerLedgerEntry>[];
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
