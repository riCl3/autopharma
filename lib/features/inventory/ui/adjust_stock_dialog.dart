import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

/// Opens the stock adjustment dialog, optionally pre-selecting a batch.
Future<void> showAdjustStockDialog(
  BuildContext context, {
  String? initialBatchId,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _AdjustStockDialog(initialBatchId: initialBatchId),
  );
}

class _AdjustStockDialog extends ConsumerStatefulWidget {
  const _AdjustStockDialog({this.initialBatchId});

  final String? initialBatchId;

  @override
  ConsumerState<_AdjustStockDialog> createState() => _AdjustStockDialogState();
}

class _AdjustStockDialogState extends ConsumerState<_AdjustStockDialog> {
  final _quantityController = TextEditingController();
  String? _batchId;
  StockAdjustmentReason? _reason;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _batchId = widget.initialBatchId;
  }

  @override
  void dispose() {
    _quantityController.dispose();
    super.dispose();
  }

  String get _quantityLabel {
    switch (_reason) {
      case StockAdjustmentReason.damaged:
        return 'Units to remove';
      case StockAdjustmentReason.expired:
        return 'Units to write off';
      case StockAdjustmentReason.correction:
        return 'New total quantity';
      case StockAdjustmentReason.other:
        return 'Adjustment amount';
      case null:
        return 'Quantity';
    }
  }

  String get _quantityHint {
    switch (_reason) {
      case StockAdjustmentReason.damaged:
      case StockAdjustmentReason.expired:
        return 'How many units are no longer usable?';
      case StockAdjustmentReason.correction:
        return 'The corrected physical count for this batch.';
      case StockAdjustmentReason.other:
        return 'Positive adds stock, negative removes it.';
      case null:
        return 'Select a reason first.';
    }
  }

  Future<void> _submit() async {
    final state = ref.read(inventoryNotifierProvider).value;
    if (state == null) return;

    final reason = _reason;
    if (reason == null) {
      setState(() => _error = 'Select a reason for the adjustment');
      return;
    }
    final batchId = _batchId;
    if (batchId == null) {
      setState(() => _error = 'Select a batch');
      return;
    }
    final input = int.tryParse(_quantityController.text.trim());
    if (input == null) {
      setState(() => _error = 'Enter a valid whole number');
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await ref
          .read(inventoryNotifierProvider.notifier)
          .adjustStock(batchId: batchId, reason: reason, input: input);
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Stock adjustment saved')),
      );
      navigator.pop();
    } on ValidationException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the adjustment. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(inventoryNotifierProvider).value;
    final rows = state?.batchRows ?? const <InventoryBatchRow>[];
    final selectedRow = rows.where((r) => r.batch.id == _batchId).firstOrNull;
    final batchValue = selectedRow == null ? null : _batchId;

    return Dialog(
      backgroundColor: tokens.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: tokens.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.tune_rounded,
                      size: 19,
                      color: tokens.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Adjust stock',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: tokens.textPrimary,
                            letterSpacing: -0.2,
                          ),
                        ),
                        Text(
                          'Manual batch correction with an audit trail.',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: tokens.textSecondary,
                    ),
                    splashRadius: 18,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _FieldLabel(text: 'Batch', tokens: tokens),
              const SizedBox(height: 6),
              _DropdownShell(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: batchValue,
                    isExpanded: true,
                    dropdownColor: tokens.surface,
                    borderRadius: BorderRadius.circular(12),
                    hint: Text(
                      'Select a batch',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: tokens.textMuted,
                      ),
                    ),
                    icon: Icon(
                      Icons.expand_more_rounded,
                      size: 18,
                      color: tokens.textSecondary,
                    ),
                    items: rows
                        .map(
                          (row) => DropdownMenuItem<String>(
                            value: row.batch.id,
                            child: Text(
                              '${row.medicine.name} · ${row.batch.batchNumber} (${row.batch.quantity} left)',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: _saving
                        ? null
                        : (value) => setState(() {
                            _batchId = value;
                            _error = null;
                          }),
                  ),
                ),
              ),
              if (selectedRow != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Expiry: ${selectedRow.batch.expiryDate == null ? 'No expiry' : dates.DateUtils.display(selectedRow.batch.expiryDate!)}'
                  ' · ${selectedRow.status}',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: tokens.textMuted,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _FieldLabel(text: 'Reason', tokens: tokens),
              const SizedBox(height: 6),
              _DropdownShell(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<StockAdjustmentReason>(
                    value: _reason,
                    isExpanded: true,
                    dropdownColor: tokens.surface,
                    borderRadius: BorderRadius.circular(12),
                    hint: Text(
                      'Select a reason (required)',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: tokens.textMuted,
                      ),
                    ),
                    icon: Icon(
                      Icons.expand_more_rounded,
                      size: 18,
                      color: tokens.textSecondary,
                    ),
                    items: StockAdjustmentReason.values
                        .map(
                          (reason) => DropdownMenuItem<StockAdjustmentReason>(
                            value: reason,
                            child: Text(
                              reason.label,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: _saving
                        ? null
                        : (value) => setState(() {
                            _reason = value;
                            _error = null;
                          }),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _quantityController,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(
                  signed: true,
                ),
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.textPrimary,
                ),
                decoration: InputDecoration(
                  labelText: _quantityLabel,
                  helperText: _quantityHint,
                  helperMaxLines: 2,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.danger.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: tokens.danger.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: tokens.danger,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: tokens.danger,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _saving ? null : _submit,
                      icon: _saving
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.check_rounded, size: 17),
                      label: Text(_saving ? 'Saving…' : 'Save adjustment'),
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
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text, required this.tokens});

  final String text;
  final AppTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: tokens.textSecondary,
        letterSpacing: 0.3,
      ),
    );
  }
}

class _DropdownShell extends StatelessWidget {
  const _DropdownShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: child,
    );
  }
}
