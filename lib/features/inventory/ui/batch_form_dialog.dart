import 'package:drift/drift.dart' hide Column;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';

/// Opens the batch create/edit form (plan B1). Pass [existing] to edit.
Future<void> showBatchFormDialog(
  BuildContext context, {
  required List<Medicine> medicines,
  InventoryBatchData? existing,
  String? initialMedicineId,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _BatchFormDialog(
      medicines: medicines,
      existing: existing,
      initialMedicineId: initialMedicineId,
    ),
  );
}

class _BatchFormDialog extends ConsumerStatefulWidget {
  const _BatchFormDialog({
    required this.medicines,
    this.existing,
    this.initialMedicineId,
  });

  final List<Medicine> medicines;
  final InventoryBatchData? existing;

  /// Preselects the medicine (e.g. decoded from a scanned QR/barcode).
  final String? initialMedicineId;

  @override
  ConsumerState<_BatchFormDialog> createState() => _BatchFormDialogState();
}

class _BatchFormDialogState extends ConsumerState<_BatchFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _batchNumberCtrl = TextEditingController();
  final _quantityCtrl = TextEditingController();
  final _purchaseCtrl = TextEditingController();
  final _sellingCtrl = TextEditingController();
  String? _medicineId;
  DateTime? _manufacturingDate;
  DateTime? _expiryDate;
  String? _error;
  bool _saving = false;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _medicineId = existing.medicineId;
      _batchNumberCtrl.text = existing.batchNumber;
      _quantityCtrl.text = '${existing.quantity}';
      if (existing.purchasePriceCents != null) {
        _purchaseCtrl.text = (existing.purchasePriceCents! / 100)
            .toStringAsFixed(2);
      }
      if (existing.sellingPriceCents != null) {
        _sellingCtrl.text = (existing.sellingPriceCents! / 100).toStringAsFixed(
          2,
        );
      }
      _manufacturingDate = existing.manufacturingDate;
      _expiryDate = existing.expiryDate;
    } else if (widget.initialMedicineId != null &&
        widget.medicines.any((m) => m.id == widget.initialMedicineId)) {
      _medicineId = widget.initialMedicineId;
    } else if (widget.medicines.isNotEmpty) {
      _medicineId = widget.medicines.first.id;
    }
  }

  @override
  void dispose() {
    _batchNumberCtrl.dispose();
    _quantityCtrl.dispose();
    _purchaseCtrl.dispose();
    _sellingCtrl.dispose();
    super.dispose();
  }

  int? _parsePaise(String text) {
    final value = double.tryParse(text.trim());
    if (value == null) return null;
    return (value * 100).round();
  }

  Future<void> _pickDate({required bool manufacturing}) async {
    final initial =
        (manufacturing ? _manufacturingDate : _expiryDate) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (manufacturing) {
        _manufacturingDate = picked;
      } else {
        _expiryDate = picked;
      }
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final medicineId = _medicineId;
    if (medicineId == null) {
      setState(() => _error = 'Select a medicine');
      return;
    }
    final quantity = int.tryParse(_quantityCtrl.text.trim());
    if (quantity == null || quantity < 0) {
      setState(() => _error = 'Enter a valid quantity');
      return;
    }
    final purchase = _purchaseCtrl.text.trim().isEmpty
        ? null
        : _parsePaise(_purchaseCtrl.text);
    final selling = _sellingCtrl.text.trim().isEmpty
        ? null
        : _parsePaise(_sellingCtrl.text);
    if (_purchaseCtrl.text.trim().isNotEmpty && purchase == null) {
      setState(() => _error = 'Enter a valid purchase price');
      return;
    }
    if (_sellingCtrl.text.trim().isNotEmpty && selling == null) {
      setState(() => _error = 'Enter a valid selling price');
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final notifier = ref.read(inventoryNotifierProvider.notifier);
      final existing = widget.existing;
      if (existing == null) {
        await notifier.createBatch(
          medicineId: medicineId,
          batchNumber: _batchNumberCtrl.text,
          quantity: quantity,
          purchasePriceCents: purchase,
          sellingPriceCents: selling,
          manufacturingDate: _manufacturingDate,
          expiryDate: _expiryDate,
        );
      } else {
        await notifier.updateBatch(
          existing.copyWith(
            medicineId: medicineId,
            batchNumber: _batchNumberCtrl.text.trim(),
            quantity: quantity,
            purchasePriceCents: Value(purchase),
            sellingPriceCents: Value(selling),
            manufacturingDate: Value(_manufacturingDate),
            expiryDate: Value(_expiryDate),
            updatedAt: DateTime.now(),
          ),
        );
      }
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(_editing ? 'Batch updated' : 'Batch added')),
      );
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the batch. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final medicine = widget.medicines
        .where((m) => m.id == _medicineId)
        .firstOrNull;

    Widget dateField(String label, DateTime? value, VoidCallback onPick) {
      return InkWell(
        onTap: _saving ? null : onPick,
        child: InputDecorator(
          decoration: InputDecoration(labelText: label),
          child: Text(
            value == null ? 'Not set' : dates.DateUtils.display(value),
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: tokens.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _editing ? 'Edit batch' : 'Add batch',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _medicineId,
                  decoration: const InputDecoration(labelText: 'Medicine'),
                  isExpanded: true,
                  items: [
                    for (final m in widget.medicines)
                      DropdownMenuItem(value: m.id, child: Text(m.name)),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _medicineId = v),
                  validator: (v) => v == null ? 'Select a medicine' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _batchNumberCtrl,
                  decoration: const InputDecoration(labelText: 'Batch number'),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Batch number is required'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _quantityCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _purchaseCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Purchase price (₹)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _sellingCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Selling price (₹)',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: dateField(
                        'Manufacturing date',
                        _manufacturingDate,
                        () => _pickDate(manufacturing: true),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: dateField(
                        'Expiry date',
                        _expiryDate,
                        () => _pickDate(manufacturing: false),
                      ),
                    ),
                  ],
                ),
                if (medicine != null && !_editing) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Defaults come from ${medicine.name} when left blank only '
                    'in reports — prices above are stored per batch.',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11,
                      color: tokens.textMuted,
                    ),
                  ),
                ],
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
                        label: Text(_saving ? 'Saving…' : 'Save batch'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
