import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/inventory/ui/adjust_stock_dialog.dart';
import 'package:autopharma/features/inventory/ui/batch_form_dialog.dart';

/// Batch detail panel (plan B3): batch facts, usable/expired breakdown and
/// the chronological movement timeline from the ledger.
Future<void> showBatchDetailDialog(
  BuildContext context, {
  required InventoryBatchRow row,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _BatchDetailDialog(row: row),
  );
}

class _BatchDetailDialog extends ConsumerWidget {
  const _BatchDetailDialog({required this.row});

  final InventoryBatchRow row;

  String _signed(int v) => v > 0 ? '+$v' : '$v';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final batch = row.batch;
    final medicine = row.medicine;
    final expired = row.isExpired;
    final usable = usableQuantity(batch);
    final expiredQty = expired ? batch.quantity : 0;

    return Dialog(
      backgroundColor: tokens.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                medicine.name,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Batch ${batch.batchNumber} · ${row.status}',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 24,
                runSpacing: 10,
                children: [
                  _fact('Quantity', '${batch.quantity}', tokens),
                  _fact('Usable', '$usable', tokens),
                  _fact('Expired', '$expiredQty', tokens),
                  _fact(
                    'Manufacturing date',
                    batch.manufacturingDate == null
                        ? 'Not recorded'
                        : dates.DateUtils.display(batch.manufacturingDate!),
                    tokens,
                  ),
                  _fact(
                    'Expiry date',
                    batch.expiryDate == null
                        ? 'No expiry'
                        : dates.DateUtils.display(batch.expiryDate!),
                    tokens,
                  ),
                  _fact(
                    'Purchase price',
                    CurrencyUtils.format(
                      batch.purchasePriceCents ??
                          medicine.purchasePriceCents ??
                          medicine.sellPriceCents,
                    ),
                    tokens,
                  ),
                  _fact(
                    'Selling price',
                    CurrencyUtils.format(
                      batch.sellingPriceCents ?? medicine.sellPriceCents,
                    ),
                    tokens,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                'Movement history',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              FutureBuilder(
                future: ref
                    .read(inventoryNotifierProvider.notifier)
                    .getBatchMovements(batch.id),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final movements = snapshot.data ?? const [];
                  if (movements.isEmpty) {
                    return Text(
                      'No movements recorded for this batch yet.',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12.5,
                        color: tokens.textMuted,
                      ),
                    );
                  }
                  return Column(
                    children: [
                      for (final m in movements)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 130,
                                child: Text(
                                  dates.DateUtils.display(m.createdAt),
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 11.5,
                                    color: tokens.textMuted,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  '${m.type.replaceAll('_', ' ')}'
                                  '${m.note != null ? ' · ${m.note}' : ''}',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                _signed(m.quantity),
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: m.quantity >= 0
                                      ? tokens.success
                                      : tokens.danger,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                        showBatchFormDialog(
                          context,
                          medicines: [medicine],
                          existing: batch,
                        );
                      },
                      child: const Text('Edit batch'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.tune_rounded, size: 16),
                      label: const Text('Adjust stock'),
                      onPressed: () {
                        Navigator.of(context).pop();
                        showAdjustStockDialog(
                          context,
                          initialBatchId: batch.id,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fact(String label, String value, AppTokens tokens) {
    return SizedBox(
      width: 150,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: tokens.textMuted,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
