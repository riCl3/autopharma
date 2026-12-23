import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:autopharma/core/data/attachment_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_card.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/features/purchases/domain/purchase_notifier.dart';
import 'package:autopharma/features/purchases/ui/purchase_payment_dialog.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/purchases/ui/purchase_return_dialog.dart';
import 'package:autopharma/features/suppliers/domain/supplier_notifier.dart';

/// Purchase detail (plan P4-P6): header, lines, totals, attachment, payment & return.
class PurchaseDetailScreen extends ConsumerStatefulWidget {
  final String purchaseId;

  const PurchaseDetailScreen({super.key, required this.purchaseId});

  @override
  ConsumerState<PurchaseDetailScreen> createState() =>
      _PurchaseDetailScreenState();
}

class _PurchaseDetailScreenState extends ConsumerState<PurchaseDetailScreen> {
  Future<void> _attachInvoice(Purchase purchase) async {
    const service = AttachmentService();
    String? source = await service.pickFilePath();
    if (source == null && mounted) {
      final ctrl = TextEditingController();
      source = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Attach supplier invoice'),
          content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              labelText: 'Invoice file path (PDF / image)',
              hintText: r'C:\path\to\invoice.pdf',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(ctrl.text.trim()),
              child: const Text('Attach'),
            ),
          ],
        ),
      );
    }
    if (source == null || source.trim().isEmpty || !mounted) return;
    try {
      final stored = await service.copyPurchaseAttachment(
        source,
        prefix: purchase.docNumber.replaceAll('/', '-'),
      );
      await ref
          .read(purchaseRepositoryProvider)
          .setAttachmentPath(purchase.id, stored);
      ref.invalidate(purchaseNotifierProvider);
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not attach file: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final repo = ref.watch(purchaseRepositoryProvider);
    final suppliers = ref.watch(supplierNotifierProvider).value ?? const [];
    final medicineNames = {
      for (final m in ref.watch(medicineNotifierProvider).value ?? const [])
        m.id: m.name,
    };

    return FutureBuilder(
      future: () async {
        final purchase = await repo.getById(widget.purchaseId);
        final items = purchase == null
            ? const []
            : await repo.getItems(widget.purchaseId);
        return (purchase, items);
      }(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const AppScaffold(
            title: 'Purchase',
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final (purchase, items) = snapshot.data ?? (null, const []);
        if (purchase == null) {
          return const AppScaffold(
            title: 'Purchase',
            body: Center(child: Text('Purchase not found')),
          );
        }
        final supplierName = suppliers
            .where((s) => s.id == purchase.supplierId)
            .firstOrNull
            ?.name;
        final due = purchase.totalCents - purchase.paidCents;

        Widget moneyRow(String label, int cents, {bool bold = false}) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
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

        return AppScaffold(
          title: purchase.docNumber,
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                [
                  supplierName ?? 'Unknown supplier',
                  if (purchase.invoiceNo != null)
                    'Invoice ${purchase.invoiceNo}',
                  dates.DateUtils.display(purchase.invoiceDate),
                  if (purchase.dueDate != null)
                    'Due ${dates.DateUtils.display(purchase.dueDate!)}',
                ].join(' · '),
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final item in items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${medicineNames[item.medicineId] ?? item.medicineId} · ${item.batchNumber}\n'
                                '${item.quantity} × ${CurrencyUtils.format(item.rateCents)}'
                                '${item.freeQuantity > 0 ? ' (+${item.freeQuantity} free)' : ''}'
                                ' · GST ${item.gstRate}%',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12.5,
                                  color: tokens.textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              CurrencyUtils.format(item.lineTotalCents),
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 24),
                    moneyRow('Taxable value', purchase.subtotalCents),
                    moneyRow('Discount', -purchase.discountCents),
                    moneyRow('GST', purchase.taxCents),
                    moneyRow('Total', purchase.totalCents, bold: true),
                    moneyRow('Paid', purchase.paidCents),
                    if (due > 0) moneyRow('Due', due, bold: true),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AppCard(
                child: Row(
                  children: [
                    const Icon(Icons.attach_file, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        purchase.attachmentPath == null
                            ? 'No supplier invoice attached'
                            : p.basename(purchase.attachmentPath!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (purchase.attachmentPath != null)
                      TextButton(
                        onPressed: () async {
                          final ok = await const AttachmentService()
                              .openAttachment(purchase.attachmentPath!);
                          if (!ok && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Attached file could not be opened'),
                              ),
                            );
                          }
                        },
                        child: const Text('Open'),
                      ),
                    TextButton(
                      onPressed: () => _attachInvoice(purchase),
                      child: Text(
                        purchase.attachmentPath == null ? 'Attach' : 'Replace',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (due > 0)
                    Expanded(
                      child: AppButton(
                        text: 'Record Payment',
                        icon: Icons.payments_outlined,
                        onPressed: () => showPurchasePaymentDialog(
                          context,
                          purchaseId: purchase.id,
                          dueCents: due,
                        ),
                      ),
                    ),
                  if (due > 0) const SizedBox(width: 12),
                  Expanded(
                    child: AppButton(
                      text: 'Return Items',
                      icon: Icons.assignment_return_outlined,
                      outlined: true,
                      onPressed: () => showPurchaseReturnDialog(
                        context,
                        purchaseId: purchase.id,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
