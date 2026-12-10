import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_card.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/app_text_field.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';

/// Add / edit medicine form. Collects input (UI state) and validates via notifier.
class MedicineFormScreen extends ConsumerStatefulWidget {
  final String? medicineId;

  const MedicineFormScreen({super.key, this.medicineId});

  @override
  ConsumerState<MedicineFormScreen> createState() => _MedicineFormScreenState();
}

class _MedicineFormScreenState extends ConsumerState<MedicineFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _stockCtrl = TextEditingController();
  final _thresholdCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(medicineNotifierProvider).maybeWhen(
        data: (list) {
          final med = list.firstWhereOrNull((m) => m.id == widget.medicineId);
          if (med != null) {
            _nameCtrl.text = med.name;
            _skuCtrl.text = med.sku ?? '';
            _priceCtrl.text = (med.priceCents / 100).toStringAsFixed(2);
            _stockCtrl.text = med.stock.toString();
            _thresholdCtrl.text = med.lowStockThreshold.toString();
          }
        },
        loading: () {},
        error: (_, __) {},
        orElse: () {},
      );
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _skuCtrl.dispose();
    _priceCtrl.dispose();
    _stockCtrl.dispose();
    _thresholdCtrl.dispose();
    super.dispose();
  }

  int? _parseCents(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    final parsed = double.tryParse(text.trim());
    if (parsed == null) return null;
    return (parsed * 100).round();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final priceCents = _parseCents(_priceCtrl.text);
    final stock = int.tryParse(_stockCtrl.text.trim()) ?? 0;
    final threshold = int.tryParse(_thresholdCtrl.text.trim()) ?? 10;
    if (priceCents == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid price')));
      return;
    }
    final notifier = ref.read(medicineNotifierProvider.notifier);
    try {
      await notifier.saveMedicine(
        id: widget.medicineId ?? '',
        name: _nameCtrl.text,
        sku: _skuCtrl.text.trim().isEmpty ? null : _skuCtrl.text.trim(),
        priceCents: priceCents,
        stock: stock,
        lowStockThreshold: threshold,
      );
      if (context.mounted) context.pop();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Theme.of(context).colorScheme.error),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: widget.medicineId == null ? 'Add Medicine' : 'Edit Medicine',
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            AppCard(
              child: Column(
                children: [
                  AppTextField(
                    controller: _nameCtrl,
                    label: 'Medicine Name',
                    prefixIcon: Icons.medication,
                    validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _skuCtrl,
                    label: 'SKU (optional)',
                    prefixIcon: Icons.label,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: AppTextField(
                          controller: _priceCtrl,
                          label: 'Price',
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          validator: (v) => _parseCents(v) == null ? 'Valid price' : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AppTextField(
                          controller: _stockCtrl,
                          label: 'Stock',
                          keyboardType: TextInputType.number,
                          validator: (v) => int.tryParse(v?.trim() ?? '') == null ? 'Valid qty' : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _thresholdCtrl,
                    label: 'Low stock threshold',
                    keyboardType: TextInputType.number,
                    validator: (v) => int.tryParse(v?.trim() ?? '') == null ? 'Valid qty' : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            AppButton(
              text: widget.medicineId == null ? 'Add Medicine' : 'Save Changes',
              icon: Icons.save,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}

/// Needed by form screens to prefill existing records.
extension _FirstWhereOrNullMedicine on Iterable<Medicine> {
  Medicine? firstWhereOrNull(bool Function(Medicine) test) {
    for (final e in this) {
      if (test(e)) return e;
    }
    return null;
  }
}
