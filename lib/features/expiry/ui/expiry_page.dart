import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/reporting/export_service.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/app_card.dart';
import 'package:autopharma/core/widgets/app_stat_card.dart';
import 'package:autopharma/core/widgets/empty_state.dart';
import 'package:autopharma/core/widgets/status_pill.dart';
import 'package:autopharma/features/expiry/data/expiry_repository.dart';
import 'package:autopharma/features/expiry/domain/expiry_notifier.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/inventory/ui/adjust_stock_dialog.dart';
import 'package:autopharma/features/inventory/ui/batch_detail_dialog.dart';
import 'package:autopharma/features/purchases/ui/purchase_return_dialog.dart';

enum _ExpiryFilter { all, expired, days30, days60, days90, returnEligible }

/// Dedicated Expiry Management hub (§9): batch-wise expiry monitoring,
/// 30/60/90-day filters, expired stock write-off, and supplier return eligibility.
class ExpiryPage extends ConsumerStatefulWidget {
  const ExpiryPage({super.key});

  @override
  ConsumerState<ExpiryPage> createState() => _ExpiryPageState();
}

class _ExpiryPageState extends ConsumerState<ExpiryPage> {
  _ExpiryFilter _filter = _ExpiryFilter.all;
  String _query = '';
  bool _exporting = false;

  List<ExpiryBatchEntry> _visibleEntries(ExpirySnapshot snapshot) {
    final base = switch (_filter) {
      _ExpiryFilter.all => snapshot.entries,
      _ExpiryFilter.expired => snapshot.expired,
      _ExpiryFilter.days30 => snapshot.within30,
      _ExpiryFilter.days60 => snapshot.within60,
      _ExpiryFilter.days90 => snapshot.within90,
      _ExpiryFilter.returnEligible => snapshot.returnEligible,
    };
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return base;
    return base.where((e) {
      return e.medicine.name.toLowerCase().contains(q) ||
          e.batch.batchNumber.toLowerCase().contains(q) ||
          e.returnOptions.any(
            (o) =>
                o.supplierName.toLowerCase().contains(q) ||
                o.purchaseDocNumber.toLowerCase().contains(q),
          );
    }).toList();
  }

  Future<void> _export(
    List<ExpiryBatchEntry> rows, {
    required bool asCsv,
    required bool printNow,
  }) async {
    setState(() => _exporting = true);
    try {
      const exporter = ExportService();
      const headers = [
        'Medicine',
        'Batch',
        'Expiry Date',
        'Status',
        'Qty',
        'Cost Value',
        'Return Eligible',
      ];
      final dataRows = [
        for (final e in rows)
          [
            e.medicine.name,
            e.batch.batchNumber,
            dates.DateUtils.display(e.batch.expiryDate!),
            e.isExpired ? 'Expired (${-e.daysLeft}d ago)' : '${e.daysLeft}d left',
            e.batch.quantity,
            CurrencyUtils.format(e.stockCostCents),
            e.isReturnEligible
                ? '${e.totalReturnableUnits} (${e.returnOptions.first.supplierName})'
                : 'No',
          ],
      ];
      if (asCsv) {
        final file = await exporter.writeCsv(
          fileName: 'expiry_report',
          headers: headers,
          rows: dataRows,
        );
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('CSV saved to ${file.path}')));
        }
      } else {
        final bytes = await exporter.buildPdf(
          title: 'Expiry Management Report',
          subtitle: 'Generated ${dates.DateUtils.display(DateTime.now())}',
          headers: headers,
          rows: dataRows,
        );
        if (printNow) {
          await exporter.printPdf(bytes, name: 'Expiry Report');
        } else {
          final file = await exporter.writePdf(
            fileName: 'expiry_report',
            bytes: bytes,
          );
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('PDF saved to ${file.path}')));
          }
        }
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _returnToSupplier(ExpiryBatchEntry entry) async {
    if (entry.returnOptions.isEmpty) return;
    String? chosenPurchaseId;
    if (entry.returnOptions.length == 1) {
      chosenPurchaseId = entry.returnOptions.single.purchaseId;
    } else {
      chosenPurchaseId = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Return ${entry.batch.batchNumber} to supplier'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final opt in entry.returnOptions)
                  ListTile(
                    title: Text('${opt.supplierName} (${opt.purchaseDocNumber})'),
                    subtitle: Text(
                      'Up to ${opt.returnableQuantity} units eligible',
                    ),
                    onTap: () => Navigator.of(context).pop(opt.purchaseId),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
    }
    if (chosenPurchaseId == null || !mounted) return;
    await showPurchaseReturnDialog(context, purchaseId: chosenPurchaseId);
    ref.invalidate(inventoryNotifierProvider);
    ref.invalidate(expiryNotifierProvider);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final asyncSnapshot = ref.watch(expiryNotifierProvider);

    return asyncSnapshot.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Could not load expiry data: $e')),
      data: (snapshot) {
        final visible = _visibleEntries(snapshot);
        return ListView(
          padding: EdgeInsets.zero,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final headerText = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Expiry Management',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: tokens.textPrimary,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Expired stock is blocked from POS billing; return eligible stock to suppliers or write off.',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                );
                final actions = Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _exporting || visible.isEmpty
                          ? null
                          : () => _export(visible, asCsv: true, printNow: false),
                      icon: const Icon(Icons.table_chart_outlined, size: 17),
                      label: const Text('CSV'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _exporting || visible.isEmpty
                          ? null
                          : () => _export(visible, asCsv: false, printNow: true),
                      icon: const Icon(Icons.print_outlined, size: 17),
                      label: const Text('Print'),
                    ),
                  ],
                );
                if (constraints.maxWidth < 760) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [headerText, const SizedBox(height: 12), actions],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: headerText),
                    const SizedBox(width: 12),
                    actions,
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            _kpiGrid(snapshot, tokens),
            const SizedBox(height: 16),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Search medicine, batch or supplier',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _chip(_ExpiryFilter.all, 'All (${snapshot.entries.length})'),
                _chip(
                  _ExpiryFilter.expired,
                  'Expired (${snapshot.expired.length})',
                ),
                _chip(
                  _ExpiryFilter.days30,
                  '≤ 30 days (${snapshot.within30.length})',
                ),
                _chip(
                  _ExpiryFilter.days60,
                  '≤ 60 days (${snapshot.within60.length})',
                ),
                _chip(
                  _ExpiryFilter.days90,
                  '≤ 90 days (${snapshot.within90.length})',
                ),
                _chip(
                  _ExpiryFilter.returnEligible,
                  'Return-eligible (${snapshot.returnEligible.length})',
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (visible.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 32),
                child: EmptyState(
                  icon: Icons.check_circle_outline,
                  title: 'No batches in this filter',
                  subtitle: 'No expired or near-expiry stock matches.',
                ),
              )
            else
              for (final entry in visible) ...[
                _entryCard(entry, tokens),
                const SizedBox(height: 10),
              ],
          ],
        );
      },
    );
  }

  Widget _chip(_ExpiryFilter value, String label) {
    return ChoiceChip(
      label: Text(label),
      selected: _filter == value,
      onSelected: (_) => setState(() => _filter = value),
    );
  }

  Widget _kpiGrid(ExpirySnapshot snapshot, AppTokens tokens) {
    final cards = [
      AppStatCard(
        label: 'Expired stock',
        value: '${snapshot.expired.length}',
        caption:
            '${snapshot.expiredUnits} units · ${CurrencyUtils.format(snapshot.expiredCostCents)}',
        icon: Icons.event_busy_outlined,
        accentColor: tokens.danger,
      ),
      AppStatCard(
        label: 'Expiring ≤ 30d',
        value: '${snapshot.within30.length}',
        caption: 'Immediate clearance',
        icon: Icons.schedule_rounded,
        accentColor: tokens.warning,
      ),
      AppStatCard(
        label: 'Expiring ≤ 60d',
        value: '${snapshot.within60.length}',
        caption: 'Within 2 months',
        icon: Icons.calendar_month_outlined,
        accentColor: tokens.info,
      ),
      AppStatCard(
        label: 'Return-eligible',
        value: '${snapshot.returnEligibleUnits}',
        caption: '${snapshot.returnEligible.length} batches linked to PO/bills',
        icon: Icons.assignment_return_outlined,
        accentColor: tokens.primary,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 960
            ? 4
            : constraints.maxWidth >= 560
            ? 2
            : 1;
        if (cols == 1) {
          return Column(
            children: [
              for (final c in cards) ...[c, const SizedBox(height: 10)],
            ],
          );
        }
        if (cols == 2) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: cards[0]),
                  const SizedBox(width: 12),
                  Expanded(child: cards[1]),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: cards[2]),
                  const SizedBox(width: 12),
                  Expanded(child: cards[3]),
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: cards[i]),
            ],
          ],
        );
      },
    );
  }

  Widget _entryCard(ExpiryBatchEntry entry, AppTokens tokens) {
    final pillColor = entry.isExpired
        ? tokens.danger
        : entry.daysLeft <= 30
        ? tokens.warning
        : tokens.info;
    final pillText = entry.isExpired
        ? 'Expired ${-entry.daysLeft}d ago'
        : entry.daysLeft == 0
        ? 'Expires today'
        : 'In ${entry.daysLeft} days';

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${entry.medicine.name} · Batch ${entry.batch.batchNumber}',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Expiry ${dates.DateUtils.display(entry.batch.expiryDate!)} · '
                      '${entry.batch.quantity} units · Cost ${CurrencyUtils.format(entry.stockCostCents)}'
                      '${entry.medicine.rackLocation != null ? ' · Rack ${entry.medicine.rackLocation}' : ''}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(label: pillText, color: pillColor),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (entry.isReturnEligible)
                StatusPill(
                  label:
                      'Returnable: ${entry.totalReturnableUnits} → ${entry.returnOptions.first.supplierName} (${entry.returnOptions.first.purchaseDocNumber})',
                  color: tokens.success,
                )
              else
                Text(
                  'No returnable purchase linked',
                  style: TextStyle(fontSize: 12, color: tokens.textMuted),
                ),
              if (entry.isReturnEligible)
                ElevatedButton.icon(
                  onPressed: () => _returnToSupplier(entry),
                  icon: const Icon(Icons.assignment_return_outlined, size: 16),
                  label: const Text('Return to supplier'),
                ),
              if (entry.isExpired)
                OutlinedButton.icon(
                  onPressed: () async {
                    await showAdjustStockDialog(
                      context,
                      initialBatchId: entry.batch.id,
                    );
                    ref.invalidate(expiryNotifierProvider);
                  },
                  icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                  label: const Text('Write off'),
                ),
              TextButton(
                onPressed: () => showBatchDetailDialog(
                  context,
                  row: InventoryBatchRow(item: entry.item, batch: entry.batch),
                ),
                child: const Text('Batch details'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
