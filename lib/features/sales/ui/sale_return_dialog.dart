import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/logging/diagnostics.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';

/// Sale return / credit note (plan SA8): partial quantities per line,
/// refund mode, restock toggle (expired/damaged goods return without
/// restocking). Over-return is blocked by the repository.
Future<void> showSaleReturnDialog(
  BuildContext context, {
  required String saleId,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _SaleReturnDialog(saleId: saleId),
  );
}

class _SaleReturnDialog extends ConsumerStatefulWidget {
  const _SaleReturnDialog({required this.saleId});

  final String saleId;

  @override
  ConsumerState<_SaleReturnDialog> createState() => _SaleReturnDialogState();
}

class _SaleReturnDialogState extends ConsumerState<_SaleReturnDialog> {
  final _reasonCtrl = TextEditingController();
  final Map<int, TextEditingController> _qtyCtrls = {};
  List<ReturnableSaleItem> _returnable = [];
  String _refundMode = SalePaymentModes.cash;
  bool _restock = true;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    for (final c in _qtyCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(saleRepositoryProvider);
    final items = await repo.getReturnableItems(widget.saleId);
    for (final r in items) {
      _qtyCtrls[r.item.id] = TextEditingController(text: '0');
    }
    if (!mounted) return;
    setState(() {
      _returnable = items;
      _loading = false;
    });
  }

  Future<void> _save() async {
    final lines = <SaleReturnLineInput>[];
    for (final r in _returnable) {
      final qty = int.tryParse(_qtyCtrls[r.item.id]?.text.trim() ?? '');
      if (qty != null && qty > 0) {
        lines.add(SaleReturnLineInput(saleItemId: r.item.id, quantity: qty));
      }
    }
    if (lines.isEmpty) {
      setState(
        () =>
            _error = 'Enter a quantity greater than zero for at least one item',
      );
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final created = await ref
          .read(saleRepositoryProvider)
          .createSaleReturn(
            saleId: widget.saleId,
            lines: lines,
            reason: _reasonCtrl.text.trim().isEmpty
                ? null
                : _reasonCtrl.text.trim(),
            refundMode: _refundMode,
            restock: _restock,
          );
      ref.invalidate(saleNotifierProvider);
      Diagnostics.instance.info(
        'sale.return.created',
        category: 'sales',
        data: {
          'sale_id': widget.saleId,
          'return_id': created.id,
          'doc_number': created.docNumber,
          'total_cents': created.totalCents,
          'lines': lines.length,
          'restock': _restock,
          'refund_mode': _refundMode,
        },
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Return ${created.docNumber} · credit ${CurrencyUtils.format(created.totalCents)}',
          ),
        ),
      );
      navigator.pop();
    } on ValidationException catch (e, st) {
      Diagnostics.instance.recordError(
        e,
        st,
        category: 'sales',
        data: {
          'action': 'sale.return',
          'sale_id': widget.saleId,
          'lines': lines.length,
        },
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    } catch (e, st) {
      Diagnostics.instance.recordError(
        e,
        st,
        category: 'sales',
        data: {
          'action': 'sale.return',
          'sale_id': widget.saleId,
          'lines': lines.length,
        },
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not record return: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Dialog(
      backgroundColor: tokens.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Return items',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (_returnable.isEmpty)
                const Text('No items on this sale.')
              else
                for (final r in _returnable)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${r.item.medicineName ?? r.item.medicineId} · '
                            '${r.item.quantity} sold · returnable ${r.remaining}',
                          ),
                        ),
                        SizedBox(
                          width: 90,
                          child: TextField(
                            controller: _qtyCtrls[r.item.id],
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Return qty',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              const SizedBox(height: 12),
              TextField(
                controller: _reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reason (optional)',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _refundMode,
                decoration: const InputDecoration(labelText: 'Refund mode'),
                items: [
                  for (final mode in SalePaymentModes.all)
                    DropdownMenuItem(
                      value: mode,
                      child: Text(SalePaymentModes.label(mode)),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _refundMode = v ?? _refundMode),
              ),
              SwitchListTile(
                title: const Text('Restock returned items'),
                subtitle: const Text('Turn off for damaged/expired goods'),
                value: _restock,
                onChanged: _saving ? null : (v) => setState(() => _restock = v),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.danger,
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
                      onPressed: _saving || _loading ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.assignment_return_outlined,
                              size: 17,
                            ),
                      label: Text(_saving ? 'Saving…' : 'Record return'),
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
