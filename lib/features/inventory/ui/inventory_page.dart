import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/app_stat_card.dart';
import 'package:autopharma/core/widgets/empty_state.dart';
import 'package:autopharma/core/widgets/section_header.dart';
import 'package:autopharma/core/widgets/status_pill.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/core/widgets/qr_scanner_screen.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/inventory/ui/adjust_stock_dialog.dart';
import 'package:autopharma/features/inventory/ui/batch_detail_dialog.dart';
import 'package:autopharma/features/inventory/ui/batch_form_dialog.dart';
import 'package:autopharma/features/inventory/ui/inventory_charts.dart';

/// Filters available on the batch inventory table.
enum InventoryFilter {
  lowStock('Low stock'),
  outOfStock('Out of stock'),
  expired('Expired'),
  expiring30('Expiring ≤ 30 days'),
  expiring60('Expiring ≤ 60 days'),
  expiring90('Expiring ≤ 90 days');

  const InventoryFilter(this.label);

  final String label;
}

/// Batch-level inventory management: overview KPIs, expiry charts, filters and
/// a status-aware table. Every number here comes from the local SQLite DB.
class InventoryPage extends ConsumerStatefulWidget {
  const InventoryPage({super.key});

  @override
  ConsumerState<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends ConsumerState<InventoryPage> {
  final Set<InventoryFilter> _filters = {};

  Future<void> _refresh() async {
    ref.invalidate(inventoryNotifierProvider);
    await ref.read(inventoryNotifierProvider.future);
  }

  void _toggleFilter(InventoryFilter filter) {
    setState(() {
      if (!_filters.remove(filter)) _filters.add(filter);
    });
  }

  void _clearFilters() => setState(_filters.clear);

  /// QR/barcode scan → medicine by barcode → add-batch form preselected.
  Future<void> _scanMedicine(List<Medicine> medicines) async {
    final code = await scanBarcodeCode(context, title: 'Scan medicine');
    if (!mounted || code == null) return;
    final medicine = await ref
        .read(medicineRepositoryProvider)
        .getByBarcode(code);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (medicine == null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'No medicine with code $code — add it from Medicines first.',
          ),
        ),
      );
      return;
    }
    await showBatchFormDialog(
      context,
      medicines: medicines,
      initialMedicineId: medicine.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(inventoryNotifierProvider);
    return asyncState.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => _InventoryError(
        message: error.toString(),
        onRetry: () => ref.invalidate(inventoryNotifierProvider),
      ),
      data: _buildContent,
    );
  }

  Widget _buildContent(InventoryState state) {
    final tokens = context.tokens;
    final rows = _visibleRows(state);
    return RefreshIndicator(
      onRefresh: _refresh,
      color: tokens.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: [
          _buildPageHeader(state),
          const SizedBox(height: 16),
          _buildKpis(state),
          const SizedBox(height: 16),
          _buildStockFlow(state),
          const SizedBox(height: 16),
          if (state.expiredBatchCount > 0 ||
              state.nearExpiryBatchCount > 0) ...[
            _buildExpiryAlert(state),
            const SizedBox(height: 16),
          ],
          _buildCharts(state),
          const SizedBox(height: 22),
          _buildInventorySection(state, rows),
          const SizedBox(height: 22),
          _buildRecentAdjustments(state),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildPageHeader(InventoryState state) {
    final tokens = context.tokens;
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Inventory control',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: tokens.textPrimary,
            letterSpacing: -0.5,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '${state.totalMedicines} medicines · ${state.batchCount} batches tracked at batch level',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: tokens.textSecondary,
            height: 1.4,
          ),
        ),
      ],
    );

    final medicines = [for (final item in state.items) item.medicine];
    final action = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: () => _scanMedicine(medicines),
          icon: const Icon(Icons.qr_code_scanner, size: 17),
          label: const Text('Scan QR'),
        ),
        OutlinedButton.icon(
          onPressed: () => showBatchFormDialog(context, medicines: medicines),
          icon: const Icon(Icons.add_rounded, size: 17),
          label: const Text('Add batch'),
        ),
        if (ref.watch(authNotifierProvider).asData?.value.can(AppPermission.stockAdjust) ?? true) ...[
          OutlinedButton.icon(
            onPressed: () => context.push('/inventory/count'),
            icon: const Icon(Icons.fact_check_outlined, size: 17),
            label: const Text('Physical count'),
          ),
          ElevatedButton.icon(
            onPressed: () => showAdjustStockDialog(context),
            icon: const Icon(Icons.tune_rounded, size: 17),
            label: const Text('Adjust stock'),
          ),
        ],
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 760) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, const SizedBox(height: 12), action],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: title),
            const SizedBox(width: 16),
            action,
          ],
        );
      },
    );
  }

  /// Incoming/outgoing visibility (plan B5): outgoing counts sale
  /// movements; incoming stays 0 until purchase orders land in P4.
  Widget _buildStockFlow(InventoryState state) {
    final tokens = context.tokens;
    Widget stat(String label, String value) {
      return Expanded(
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
                letterSpacing: 0.7,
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

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        children: [
          stat(
            'Incoming',
            '${state.incomingUnits} unit${state.incomingUnits == 1 ? '' : 's'} on open POs',
          ),
          stat('Outgoing (30 days)', '${state.outgoingUnits30d} units sold'),
        ],
      ),
    );
  }

  Widget _buildKpis(InventoryState state) {
    final tokens = context.tokens;
    final cards = <Widget>[
      AppStatCard(
        label: 'Medicine types',
        value: '${state.totalMedicines}',
        icon: Icons.medication_outlined,
        accentColor: tokens.primary,
        caption: '${state.batchCount} batches on file',
      ),
      AppStatCard(
        label: 'Available units',
        value: CurrencyUtils.formatNumber(state.totalUsableUnits),
        icon: Icons.inventory_2_outlined,
        accentColor: tokens.info,
        caption: 'Expired stock excluded',
      ),
      AppStatCard(
        label: 'Low stock medicines',
        value: '${state.lowStockCount}',
        icon: Icons.warning_amber_rounded,
        accentColor: tokens.warning,
        caption: 'At or below threshold',
      ),
      AppStatCard(
        label: 'Out of stock',
        value: '${state.outOfStockCount}',
        icon: Icons.remove_shopping_cart_outlined,
        accentColor: tokens.danger,
        caption: 'Usable stock is zero',
      ),
      AppStatCard(
        label: 'Expired batches',
        value: '${state.expiredBatchCount}',
        icon: Icons.event_busy_outlined,
        accentColor: tokens.danger,
        caption: 'Not sellable',
      ),
      AppStatCard(
        label: 'Near expiry',
        value: '${state.nearExpiryBatchCount}',
        icon: Icons.schedule_rounded,
        accentColor: tokens.warning,
        caption: 'Expiring within 30 days',
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 1040
            ? 3
            : width >= 640
            ? 2
            : 1;
        const spacing = 12.0;
        final cardWidth = (width - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final card in cards) SizedBox(width: cardWidth, child: card),
          ],
        );
      },
    );
  }

  Widget _buildExpiryAlert(InventoryState state) {
    final tokens = context.tokens;
    final hasExpired = state.expiredBatchCount > 0;
    final accent = hasExpired ? tokens.danger : tokens.warning;

    final message = StringBuffer();
    if (state.expiredBatchCount > 0) {
      message.write(
        '${state.expiredBatchCount} expired batch${state.expiredBatchCount == 1 ? '' : 'es'} '
        'cannot be sold and is excluded from usable stock.',
      );
    }
    if (state.nearExpiryBatchCount > 0) {
      if (message.isNotEmpty) message.write(' ');
      message.write(
        '${state.nearExpiryBatchCount} batch${state.nearExpiryBatchCount == 1 ? '' : 'es'} '
        'expire within 30 days.',
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            accent.withValues(alpha: 0.14),
            accent.withValues(alpha: 0.04),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(Icons.report_problem_outlined, size: 19, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Expiry attention needed',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message.toString(),
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: tokens.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () {
              setState(() {
                _filters.add(
                  hasExpired
                      ? InventoryFilter.expired
                      : InventoryFilter.expiring30,
                );
              });
            },
            child: const Text('Review'),
          ),
        ],
      ),
    );
  }

  Widget _buildCharts(InventoryState state) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final expiry = ExpiryTimelineChart(state: state);
        final composition = StockCompositionChart(state: state);
        if (!wide) {
          return Column(
            children: [expiry, const SizedBox(height: 12), composition],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: expiry),
            const SizedBox(width: 12),
            Expanded(child: composition),
          ],
        );
      },
    );
  }

  Widget _buildInventorySection(
    InventoryState state,
    List<InventoryBatchRow> rows,
  ) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: 'Batch inventory',
          subtitle: '${rows.length} of ${state.batchCount} batches',
          trailing: _filters.isEmpty
              ? null
              : TextButton(
                  onPressed: _clearFilters,
                  child: const Text('Clear filters'),
                ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _FilterPill(
              key: const ValueKey('inventory-filter-all'),
              label: 'All',
              selected: _filters.isEmpty,
              onTap: _clearFilters,
            ),
            for (final filter in InventoryFilter.values)
              _FilterPill(
                key: ValueKey('inventory-filter-${filter.name}'),
                label: filter.label,
                selected: _filters.contains(filter),
                onTap: () => _toggleFilter(filter),
              ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            // Fill wider viewports instead of leaving a blank strip (B8).
            final tableWidth = constraints.maxWidth < 1050
                ? 1050.0
                : constraints.maxWidth;
            return Container(
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: tokens.border),
                boxShadow: tokens.cardShadow,
              ),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: tableWidth,
                  child: Column(
                    children: [
                      _buildTableHeader(),
                      if (rows.isEmpty)
                        SizedBox(
                          height: 220,
                          child: EmptyState(
                            icon: Icons.filter_alt_off_outlined,
                            title: 'No batches match these filters',
                            subtitle: _filters.isEmpty
                                ? 'Add batches to start tracking stock.'
                                : 'Try clearing or changing the filters.',
                            action: _filters.isEmpty
                                ? null
                                : TextButton(
                                    onPressed: _clearFilters,
                                    child: const Text('Clear filters'),
                                  ),
                          ),
                        )
                      else
                        for (var i = 0; i < rows.length; i++)
                          _buildBatchRow(rows[i], i),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildTableHeader() {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.surfaceAlt,
        border: Border(bottom: BorderSide(color: tokens.border)),
      ),
      child: Row(
        children: [
          _headerCell('MEDICINE', 200),
          _headerCell('BATCH', 100),
          _headerCell('AVAILABLE', 100),
          _headerCell('PURCHASE', 110),
          _headerCell('SELLING', 110),
          _headerCell('EXPIRY', 130),
          _headerCell('STATUS', 150),
          _headerCell('', 118),
        ],
      ),
    );
  }

  Widget _headerCell(String label, double width) {
    final tokens = context.tokens;
    return SizedBox(
      width: width,
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: tokens.textMuted,
          letterSpacing: 0.7,
        ),
      ),
    );
  }

  Widget _buildBatchRow(InventoryBatchRow row, int index) {
    final tokens = context.tokens;
    final purchase =
        row.batch.purchasePriceCents ?? row.medicine.sellPriceCents;
    final selling = row.batch.sellingPriceCents ?? row.medicine.sellPriceCents;
    final status = row.status;
    final statusColor = _statusColor(status, tokens);

    final tint = row.isExpired
        ? tokens.danger.withValues(alpha: 0.05)
        : status == 'Low stock'
        ? tokens.warning.withValues(alpha: 0.06)
        : index.isEven
        ? tokens.surfaceAlt.withValues(alpha: 0.35)
        : null;

    final expiryNote = _expiryNote(row);

    return InkWell(
      onTap: () => showBatchDetailDialog(context, row: row),
      child: Container(
        color: tint,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 200,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.medicine.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tokens.textPrimary,
                    ),
                  ),
                  if (row.medicine.sku != null)
                    Text(
                      row.medicine.sku!,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.textMuted,
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: 100,
              child: Text(
                row.batch.batchNumber,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tokens.textSecondary,
                ),
              ),
            ),
            SizedBox(
              width: 100,
              child: Text(
                '${row.batch.quantity}',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: row.isExpired ? tokens.textMuted : tokens.textPrimary,
                ),
              ),
            ),
            SizedBox(
              width: 110,
              child: Text(
                CurrencyUtils.format(purchase),
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: tokens.textSecondary,
                ),
              ),
            ),
            SizedBox(
              width: 110,
              child: Text(
                CurrencyUtils.format(selling),
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tokens.textPrimary,
                ),
              ),
            ),
            SizedBox(
              width: 130,
              child: Text(
                row.batch.expiryDate == null
                    ? 'No expiry'
                    : dates.DateUtils.display(row.batch.expiryDate!),
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: row.isExpired
                      ? tokens.danger
                      : row.isExpiringSoon
                      ? tokens.warning
                      : tokens.textSecondary,
                ),
              ),
            ),
            SizedBox(
              width: 150,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StatusPill(label: status, color: statusColor),
                  if (expiryNote != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        expiryNote,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: row.isExpired ? tokens.danger : tokens.warning,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: 118,
              child: Align(
                alignment: Alignment.centerRight,
                child: (ref.watch(authNotifierProvider).asData?.value.can(AppPermission.stockAdjust) ?? true)
                    ? TextButton.icon(
                        onPressed: () => showAdjustStockDialog(
                          context,
                          initialBatchId: row.batch.id,
                        ),
                        icon: const Icon(Icons.tune_rounded, size: 14),
                        label: const Text('Adjust'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentAdjustments(InventoryState state) {
    final tokens = context.tokens;
    final recent = state.adjustments.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AppSectionHeader(
          title: 'Recent adjustments',
          subtitle: 'Persisted stock operations',
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.border),
            boxShadow: tokens.cardShadow,
          ),
          child: recent.isEmpty
              ? Row(
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 18,
                      color: tokens.textMuted,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'No adjustments recorded yet.',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    for (var i = 0; i < recent.length; i++) ...[
                      _adjustmentTile(state, recent[i]),
                      if (i != recent.length - 1)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Divider(height: 1, color: tokens.border),
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _adjustmentTile(InventoryState state, StockAdjustment adjustment) {
    final tokens = context.tokens;
    final reason = StockAdjustmentReason.fromDbValue(adjustment.reason);
    final accent = _reasonColor(reason, tokens);
    final row = state.rowForBatch(adjustment.batchId);
    final title = row == null
        ? 'Unknown batch'
        : '${row.medicine.name} · ${row.batch.batchNumber}';
    final delta = adjustment.quantity;
    final subtitle =
        '${reason?.label ?? adjustment.reason} · ${delta > 0 ? '+' : ''}$delta units';

    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(_reasonIcon(reason), size: 17, color: accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tokens.textPrimary,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          _relativeTime(adjustment.createdAt),
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: tokens.textMuted,
          ),
        ),
      ],
    );
  }

  List<InventoryBatchRow> _visibleRows(InventoryState state) {
    final rows = state.batchRows;
    if (_filters.isEmpty) return rows;
    return rows.where((row) {
      for (final filter in _filters) {
        if (!_matches(row, filter)) return false;
      }
      return true;
    }).toList();
  }

  bool _matches(InventoryBatchRow row, InventoryFilter filter) {
    switch (filter) {
      case InventoryFilter.lowStock:
        return row.item.isLowStock;
      case InventoryFilter.outOfStock:
        return row.item.isOutOfStock;
      case InventoryFilter.expired:
        return row.isExpired;
      case InventoryFilter.expiring30:
        return isNearExpiry(row.batch, withinDays: 30);
      case InventoryFilter.expiring60:
        return isNearExpiry(row.batch, withinDays: 60);
      case InventoryFilter.expiring90:
        return isNearExpiry(row.batch, withinDays: 90);
    }
  }

  Color _statusColor(String status, AppTokens tokens) {
    switch (status) {
      case 'Expired':
        return tokens.danger;
      case 'Out of stock':
        return tokens.danger;
      case 'Low stock':
        return tokens.warning;
      case 'In stock':
        return tokens.success;
      default:
        return tokens.textMuted;
    }
  }

  String? _expiryNote(InventoryBatchRow row) {
    if (row.isExpired) return 'Expired · not sellable';
    final days = daysUntilExpiry(row.batch.expiryDate);
    if (days == null || days > 30) return null;
    if (days == 0) return 'Expires today';
    return 'Expires in $days day${days == 1 ? '' : 's'}';
  }

  Color _reasonColor(StockAdjustmentReason? reason, AppTokens tokens) {
    switch (reason) {
      case StockAdjustmentReason.damaged:
        return tokens.warning;
      case StockAdjustmentReason.expired:
        return tokens.danger;
      case StockAdjustmentReason.correction:
        return tokens.info;
      case StockAdjustmentReason.other:
        return tokens.purple;
      case null:
        return tokens.textMuted;
    }
  }

  IconData _reasonIcon(StockAdjustmentReason? reason) {
    switch (reason) {
      case StockAdjustmentReason.damaged:
        return Icons.warning_amber_rounded;
      case StockAdjustmentReason.expired:
        return Icons.event_busy_outlined;
      case StockAdjustmentReason.correction:
        return Icons.fact_check_outlined;
      case StockAdjustmentReason.other:
        return Icons.tune_rounded;
      case null:
        return Icons.history_rounded;
    }
  }

  String _relativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return dates.DateUtils.display(time);
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          gradient: selected ? tokens.primaryGradient : null,
          color: selected ? null : tokens.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? Colors.transparent : tokens.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? scheme.onPrimary : tokens.textSecondary,
            letterSpacing: 0.1,
          ),
        ),
      ),
    );
  }
}

class _InventoryError extends StatelessWidget {
  const _InventoryError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: tokens.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 34, color: tokens.danger),
            const SizedBox(height: 12),
            Text(
              'Could not load inventory',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
