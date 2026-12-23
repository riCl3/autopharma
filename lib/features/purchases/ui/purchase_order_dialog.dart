import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/inventory/ui/medicine_picker_field.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/purchases/domain/purchase_notifier.dart';
import 'package:autopharma/features/suppliers/domain/supplier_notifier.dart';

/// Creates a purchase order (plan P4-P2).
Future<void> showPurchaseOrderDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _PurchaseOrderDialog(),
  );
}

class _OrderRow {
  Medicine? medicine;
  final qtyCtrl = TextEditingController(text: '1');
  final rateCtrl = TextEditingController();

  void dispose() {
    qtyCtrl.dispose();
    rateCtrl.dispose();
  }
}

class _PurchaseOrderDialog extends ConsumerStatefulWidget {
  const _PurchaseOrderDialog();

  @override
  ConsumerState<_PurchaseOrderDialog> createState() =>
      _PurchaseOrderDialogState();
}

class _PurchaseOrderDialogState extends ConsumerState<_PurchaseOrderDialog> {
  String? _supplierId;
  DateTime? _expectedDate;
  final List<_OrderRow> _rows = [_OrderRow()];
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final supplierId = _supplierId;
    if (supplierId == null) {
      setState(() => _error = 'Select a supplier');
      return;
    }
    if (_rows.any((r) => r.medicine == null)) {
      setState(() => _error = 'Select a medicine for every row');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      int rateOf(_OrderRow r) {
        final v = double.tryParse(r.rateCtrl.text.trim());
        return v == null ? 0 : (v * 100).round();
      }
      final order = await ref
          .read(purchaseNotifierProvider.notifier)
          .createPurchaseOrder(
            supplierId: supplierId,
            expectedDate: _expectedDate,
            items: [
              for (final row in _rows)
                PurchaseItemInput(
                  medicineId: row.medicine!.id,
                  batchNumber: '',
                  quantity: int.tryParse(row.qtyCtrl.text.trim()) ?? 0,
                  rateCents: rateOf(row),
                  gstRate: row.medicine!.gstRate,
                ),
            ],
          );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Order ${order.docNumber} created')),
      );
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final suppliers = (ref.watch(supplierNotifierProvider).value ?? const [])
        .where((s) => s.isActive)
        .toList();
    final medicines = ref.watch(medicineNotifierProvider).value ?? const [];
    _supplierId ??= suppliers.firstOrNull?.id;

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
                'New purchase order',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _supplierId,
                decoration: const InputDecoration(labelText: 'Supplier'),
                isExpanded: true,
                items: [
                  for (final s in suppliers)
                    DropdownMenuItem(value: s.id, child: Text(s.name)),
                ],
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _supplierId = v),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: _saving
                    ? null
                    : () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _expectedDate ?? DateTime.now(),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null && mounted) {
                          setState(() => _expectedDate = picked);
                        }
                      },
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Expected date (optional)',
                  ),
                  child: Text(
                    _expectedDate == null
                        ? 'Not set'
                        : dates.DateUtils.display(_expectedDate!),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < _rows.length; i++) ...[
                MedicinePickerField(
                  medicines: medicines,
                  onSelected: (m) => setState(() => _rows[i].medicine = m),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _rows[i].qtyCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Qty to order',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _rows[i].rateCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Expected rate (₹)',
                        ),
                      ),
                    ),
                    if (_rows.length > 1)
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        onPressed: _saving
                            ? null
                            : () => setState(() => _rows.removeAt(i).dispose()),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              OutlinedButton.icon(
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add item'),
                onPressed: _saving
                    ? null
                    : () => setState(() => _rows.add(_OrderRow())),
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
                      onPressed: _saving ? null : _save,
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
                      label: Text(_saving ? 'Saving…' : 'Create order'),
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
