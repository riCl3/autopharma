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
import 'package:autopharma/features/customers/domain/customer_notifier.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/prescriptions/domain/prescription_notifier.dart';
import 'package:autopharma/features/prescriptions/ui/prescription_detail_dialog.dart';
import 'package:autopharma/features/prescriptions/ui/prescription_form_dialog.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';
import 'package:autopharma/features/sales/invoice_pdf.dart';
import 'package:autopharma/features/sales/ui/sale_return_dialog.dart';
import 'package:autopharma/features/settings/data/settings_repository.dart';
import 'package:autopharma/features/settings/domain/settings_notifier.dart';

/// Sale detail / invoice view (plan SA6/SA7): snapshot lines, GST totals,
/// payments, print (A4 + thermal), return and cancel actions.
class SaleDetailScreen extends ConsumerStatefulWidget {
  final String saleId;

  const SaleDetailScreen({super.key, required this.saleId});

  @override
  ConsumerState<SaleDetailScreen> createState() => _SaleDetailScreenState();
}

class _SaleDetailScreenState extends ConsumerState<SaleDetailScreen> {
  Sale? _sale;
  Customer? _customer;
  Prescription? _prescription;
  List<SaleItem> _items = [];
  List<Payment> _payments = [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(saleRepositoryProvider);
    final sale = await repo.getById(widget.saleId);
    final customer = sale?.customerId == null
        ? null
        : await ref.read(customerRepositoryProvider).getById(sale!.customerId!);
    final rx = sale == null
        ? null
        : await ref.read(prescriptionRepositoryProvider).getBySaleId(sale.id);
    final items = sale == null
        ? <SaleItem>[]
        : await repo.getItems(widget.saleId);
    final payments = sale == null
        ? <Payment>[]
        : await repo.getPayments(widget.saleId);
    if (!mounted) return;
    setState(() {
      _sale = sale;
      _customer = customer;
      _prescription = rx;
      _items = items;
      _payments = payments;
      _loading = false;
    });
  }

  Future<void> _print({double? thermalWidthMm}) async {
    final sale = _sale;
    if (sale == null) return;
    setState(() => _busy = true);
    try {
      final settings = await ref.read(settingsNotifierProvider.future);
      final bytes = await buildInvoicePdf(
        sale: sale,
        items: _items,
        payments: _payments,
        customerName: _customer?.name,
        settings: settings,
        thermalWidthMm:
            thermalWidthMm ??
            InvoiceFormats.thermalWidthMm(settings.invoiceFormat),
      );
      await const ExportService().printPdf(
        bytes,
        name: sale.invoiceNo ?? 'invoice',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePdf() async {
    final sale = _sale;
    if (sale == null) return;
    setState(() => _busy = true);
    try {
      final settings = await ref.read(settingsNotifierProvider.future);
      final bytes = await buildInvoicePdf(
        sale: sale,
        items: _items,
        payments: _payments,
        customerName: _customer?.name,
        settings: settings,
        thermalWidthMm: InvoiceFormats.thermalWidthMm(settings.invoiceFormat),
      );
      final file = await const ExportService().writePdf(
        fileName: sale.invoiceNo ?? 'invoice',
        bytes: bytes,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Saved to ${file.path}')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePdf() async {
    final sale = _sale;
    if (sale == null) return;
    setState(() => _busy = true);
    try {
      final settings = await ref.read(settingsNotifierProvider.future);
      final bytes = await buildInvoicePdf(
        sale: sale,
        items: _items,
        payments: _payments,
        customerName: _customer?.name,
        settings: settings,
        thermalWidthMm: InvoiceFormats.thermalWidthMm(settings.invoiceFormat),
      );
      await const ExportService().sharePdf(
        bytes,
        fileName: sale.invoiceNo ?? 'invoice',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelSale() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel this sale?'),
        content: const Text(
          'Stock will be restored to its batches and the sale marked '
          'cancelled. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep sale'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Cancel sale'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(saleNotifierProvider.notifier).cancelSale(widget.saleId);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Sale cancelled')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _moneyRow(String label, int cents, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: bold ? FontWeight.bold : FontWeight.w500,
            ),
          ),
          Text(
            CurrencyUtils.format(cents),
            style: TextStyle(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              fontSize: bold ? 16 : 13,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    if (_loading) {
      return const AppScaffold(
        title: 'Sale Detail',
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final sale = _sale;
    if (sale == null) {
      return const AppScaffold(
        title: 'Sale Detail',
        body: Center(child: Text('Sale not found')),
      );
    }
    final completed = sale.status == 'completed';
    final canReturn =
        ref.watch(authNotifierProvider).asData?.value.can(AppPermission.returns) ??
        true;

    return AppScaffold(
      title: sale.invoiceNo ?? 'Sale Detail',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      sale.invoiceNo ?? 'Sale',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const Spacer(),
                    Text(
                      dates.DateUtils.displayTime(sale.saleDate),
                      style: TextStyle(color: tokens.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('Status: ${sale.status}'),
                if (sale.cashier != null && sale.cashier!.isNotEmpty)
                  Text(
                    'Billed by: ${sale.cashier}',
                    style: TextStyle(fontSize: 12.5, color: tokens.textSecondary),
                  ),
                if (sale.modifiedByName != null &&
                    sale.modifiedByName!.isNotEmpty)
                  Text(
                    'Modified by: ${sale.modifiedByName}',
                    style: TextStyle(fontSize: 12.5, color: tokens.textSecondary),
                  ),
                if (_customer != null)
                  InkWell(
                    onTap: () => context.push('/customers/${_customer!.id}'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        'Customer: ${_customer!.name}'
                        '${_customer!.phone != null ? ' (${_customer!.phone})' : ''}',
                        style: TextStyle(
                          color: tokens.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  )
                else if (sale.customerId != null)
                  Text('Customer: ${sale.customerId}'),
                const SizedBox(height: 12),
                _moneyRow('Subtotal', sale.subtotalCents),
                if (sale.discountCents > 0)
                  _moneyRow('Discount', -sale.discountCents),
                _moneyRow('Taxable', sale.taxableCents),
                _moneyRow('GST', sale.taxCents),
                if (sale.roundOffCents != 0)
                  _moneyRow('Round off', sale.roundOffCents),
                _moneyRow('Total', sale.totalCents, bold: true),
                const Divider(height: 20),
                _moneyRow('Paid', sale.paidCents),
                if (sale.dueCents > 0) _moneyRow('Due', sale.dueCents),
                if (_payments.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Payments: ${_payments.map((p) => '${SalePaymentModes.label(p.mode)} ${CurrencyUtils.format(p.amountCents)}').join(' · ')}',
                    style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: _prescription != null
                ? ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      _prescription!.verified
                          ? Icons.verified_outlined
                          : Icons.receipt_long_outlined,
                      color: _prescription!.verified
                          ? tokens.success
                          : tokens.warning,
                    ),
                    title: Text(
                      'Prescription ${_prescription!.rxNumber} · ${_prescription!.patientName}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${_prescription!.verified ? 'Verified by ${_prescription!.verifiedBy ?? 'Pharmacist'}' : 'Pending pharmacist verification'}'
                      '${_prescription!.doctorName != null ? ' · Dr. ${_prescription!.doctorName}' : ''}',
                    ),
                    trailing: const Text('View'),
                    onTap: () async {
                      await showPrescriptionDetailDialog(
                        context,
                        prescription: _prescription!,
                      );
                      await _load();
                    },
                  )
                : Row(
                    children: [
                      const Icon(Icons.receipt_long_outlined, size: 18),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('No prescription attached to this bill'),
                      ),
                      TextButton(
                        onPressed: () async {
                          final created = await showPrescriptionFormDialog(
                            context,
                            initialCustomerId: sale.customerId,
                            initialPatientName: _customer?.name,
                            saleId: sale.id,
                          );
                          if (created != null) await _load();
                        },
                        child: const Text('Attach Rx'),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          Text('Items', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (_items.isEmpty)
            const Center(child: Text('No items'))
          else
            ..._items.map((item) {
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(
                    item.medicineName ?? item.medicineId,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'HSN ${item.hsnCode ?? '-'} · GST ${item.gstRate ?? 0}% · '
                    '${CurrencyUtils.format(item.unitPriceCents)} each'
                    '${item.discountCents > 0 ? ' · disc ${CurrencyUtils.format(item.discountCents)}' : ''}',
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${item.quantity}x',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        CurrencyUtils.format(item.lineTotalCents),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AppButton(
                text: _busy ? 'Working…' : 'Print',
                icon: Icons.print_outlined,
                onPressed: _busy ? null : () => _print(),
              ),
              AppButton(
                text: 'Print A4',
                icon: Icons.description_outlined,
                outlined: true,
                onPressed: _busy ? null : () => _print(thermalWidthMm: null),
              ),
              AppButton(
                text: 'Thermal 80mm',
                icon: Icons.receipt_long_outlined,
                outlined: true,
                onPressed: _busy ? null : () => _print(thermalWidthMm: 80),
              ),
              AppButton(
                text: 'Save PDF',
                icon: Icons.picture_as_pdf_outlined,
                outlined: true,
                onPressed: _busy ? null : _savePdf,
              ),
              AppButton(
                text: 'Share PDF',
                icon: Icons.share_outlined,
                outlined: true,
                onPressed: _busy ? null : _sharePdf,
              ),
            ],
          ),
          if (completed && canReturn) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AppButton(
                  text: 'Return items',
                  icon: Icons.assignment_return_outlined,
                  outlined: true,
                  onPressed: _busy
                      ? null
                      : () async {
                          await showSaleReturnDialog(context, saleId: sale.id);
                          await _load();
                        },
                ),
                AppButton(
                  text: 'Exchange items',
                  icon: Icons.swap_horiz_outlined,
                  outlined: true,
                  onPressed: _busy
                      ? null
                      : () async {
                          await showSaleReturnDialog(
                            context,
                            saleId: sale.id,
                            exchangeMode: true,
                          );
                          await _load();
                        },
                ),
                AppButton(
                  text: 'Cancel sale',
                  icon: Icons.cancel_outlined,
                  outlined: true,
                  onPressed: _busy ? null : _cancelSale,
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
