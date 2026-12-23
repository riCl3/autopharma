import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/purchases/domain/purchase_notifier.dart';

/// Purchase return (plan P4-P7): pick quantities per line (never more
/// than received-and-not-yet-returned), stock leaves the batch and a
/// supplier credit is created.
Future<void> showPurchaseReturnDialog(
  BuildContext context, {
  required String purchaseId,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PurchaseReturnDialog(purchaseId: purchaseId),
  );
}

class _PurchaseReturnDialog extends ConsumerStatefulWidget {
  const _PurchaseReturnDialog({required this.purchaseId});

  final String purchaseId;

  @override
  ConsumerState<_PurchaseReturnDialog> createState() =>
      _PurchaseReturnDialogState();
}

class _PurchaseReturnDialogState extends ConsumerState<_PurchaseReturnDialog> {
  final _reasonCtrl = TextEditingController();
  final Map<String, TextEditingController> _qtyCtrls = {};
  final Map<String, int> _remaining = {};
  final Map<String, String> _titles = {};
  List<PurchaseItem> _items = [];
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
    final repo = ref.read(purchaseRepositoryProvider);
    final items = await repo.getItems(widget.purchaseId);
    final db = ref.read(appDatabaseProvider);
    final meds = await db.select(db.medicines).get();
    final medNames = {for (final m in meds) m.id: m.name};
    for (final item in items) {
      _qtyCtrls[item.id] = TextEditingController(text: '0');
      _remaining[item.id] = await repo.getReturnableQuantity(item.id);
      _titles[item.id] =
          '${medNames[item.medicineId] ?? item.medicineId} · ${item.batchNumber} '
          '(returnable ${_remaining[item.id]})';
    }
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _save() async {
    final lines = <PurchaseReturnLineInput>[];
    for (final item in _items) {
      final qty = int.tryParse(_qtyCtrls[item.id]?.text.trim() ?? '');
      if (qty != null && qty > 0) {
        lines.add(
          PurchaseReturnLineInput(purchaseItemId: item.id, quantity: qty),
        );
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
          .read(purchaseNotifierProvider.notifier)
          .createPurchaseReturn(
            purchaseId: widget.purchaseId,
            lines: lines,
            reason: _reasonCtrl.text.trim().isEmpty
                ? null
                : _reasonCtrl.text.trim(),
          );
      ref.invalidate(inventoryNotifierProvider);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Return ${created.docNumber} · credit ${CurrencyUtils.format(created.totalCents)}',
          ),
        ),
      );
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    } catch (e) {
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
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Return items to supplier',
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
              else if (_items.isEmpty)
                const Text('No items on this purchase.')
              else
                for (final item in _items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(_titles[item.id] ?? item.batchNumber),
                        ),
                        SizedBox(
                          width: 90,
                          child: TextField(
                            controller: _qtyCtrls[item.id],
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
