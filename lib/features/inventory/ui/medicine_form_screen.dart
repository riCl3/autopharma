import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_text_field.dart';
import 'package:autopharma/features/inventory/domain/medicine_draft.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/settings/domain/settings_notifier.dart';

/// Add / edit medicine master record. Pricing, tax, packing, storage and
/// prescription details are all captured here; stock itself belongs to
/// batches and is managed from the inventory module.
class MedicineFormScreen extends ConsumerStatefulWidget {
  final String? medicineId;

  const MedicineFormScreen({super.key, this.medicineId});

  @override
  ConsumerState<MedicineFormScreen> createState() => _MedicineFormScreenState();
}

class _MedicineFormScreenState extends ConsumerState<MedicineFormScreen> {
  static const _notSpecified = 'Not specified';

  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();
  final _genericCtrl = TextEditingController();
  final _manufacturerCtrl = TextEditingController();
  final _strengthCtrl = TextEditingController();
  final _packCtrl = TextEditingController();
  final _hsnCtrl = TextEditingController();
  final _barcodeCtrl = TextEditingController();
  final _categoryCtrl = TextEditingController();
  final _rackCtrl = TextEditingController();
  final _purchaseCtrl = TextEditingController();
  final _mrpCtrl = TextEditingController();
  final _sellCtrl = TextEditingController();
  final _minStockCtrl = TextEditingController(text: '10');
  final _openingCtrl = TextEditingController();

  String? _dosageForm;
  String? _saleUnit;
  int _gstRate = 12;
  bool _prescriptionRequired = false;
  bool _isActive = true;
  bool _saving = false;
  bool _prefilled = false;
  Medicine? _existing;

  bool get _isEditing => widget.medicineId != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isEditing) {
        final defaultGst =
            ref.read(settingsNotifierProvider).value?.defaultGstRate;
        if (defaultGst != null &&
            MedicineDraft.gstRates.contains(defaultGst) &&
            mounted) {
          setState(() => _gstRate = defaultGst);
        }
      }
      _prefillFrom(ref.read(medicineNotifierProvider).value);
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _nameCtrl,
      _skuCtrl,
      _brandCtrl,
      _genericCtrl,
      _manufacturerCtrl,
      _strengthCtrl,
      _packCtrl,
      _hsnCtrl,
      _barcodeCtrl,
      _categoryCtrl,
      _rackCtrl,
      _purchaseCtrl,
      _mrpCtrl,
      _sellCtrl,
      _minStockCtrl,
      _openingCtrl,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _prefillFrom(List<Medicine>? medicines) {
    final id = widget.medicineId;
    if (id == null || _prefilled || medicines == null) return;
    Medicine? medicine;
    for (final candidate in medicines) {
      if (candidate.id == id) {
        medicine = candidate;
        break;
      }
    }
    if (medicine == null) return;
    final med = medicine;
    setState(() {
      _prefilled = true;
      _existing = med;
      _nameCtrl.text = med.name;
      _skuCtrl.text = med.sku ?? '';
      _brandCtrl.text = med.brandName ?? '';
      _genericCtrl.text = med.genericName ?? '';
      _manufacturerCtrl.text = med.manufacturer ?? '';
      _strengthCtrl.text = med.strength ?? '';
      _packCtrl.text = med.packSize ?? '';
      _hsnCtrl.text = med.hsnCode ?? '';
      _barcodeCtrl.text = med.barcode ?? '';
      _categoryCtrl.text = med.category ?? '';
      _rackCtrl.text = med.rackLocation ?? '';
      _purchaseCtrl.text = _moneyText(med.purchasePriceCents);
      _mrpCtrl.text = _moneyText(med.mrpCents);
      _sellCtrl.text = _moneyText(med.sellPriceCents);
      _minStockCtrl.text = med.minStockLevel.toString();
      _dosageForm = med.dosageForm;
      _saleUnit = med.saleUnit;
      _gstRate = MedicineDraft.gstRates.contains(med.gstRate)
          ? med.gstRate
          : 12;
      _prescriptionRequired = med.prescriptionRequired;
      _isActive = med.isActive;
    });
  }

  String _moneyText(int? cents) =>
      cents == null ? '' : (cents / 100).toStringAsFixed(2);

  int? _parseCents(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    final parsed = double.tryParse(text.trim());
    if (parsed == null) return null;
    return (parsed * 100).round();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final sellPrice = _parseCents(_sellCtrl.text);
    if (sellPrice == null) {
      _snack('Enter a valid selling price');
      return;
    }

    final draft = MedicineDraft(
      id: widget.medicineId ?? '',
      name: _nameCtrl.text,
      sku: _skuCtrl.text,
      brandName: _brandCtrl.text,
      genericName: _genericCtrl.text,
      manufacturer: _manufacturerCtrl.text,
      strength: _strengthCtrl.text,
      dosageForm: _dosageForm,
      packSize: _packCtrl.text,
      saleUnit: _saleUnit,
      hsnCode: _hsnCtrl.text,
      gstRate: _gstRate,
      barcode: _barcodeCtrl.text,
      prescriptionRequired: _prescriptionRequired,
      sellPriceCents: sellPrice,
      purchasePriceCents: _parseCents(_purchaseCtrl.text),
      mrpCents: _parseCents(_mrpCtrl.text),
      minStockLevel: int.tryParse(_minStockCtrl.text.trim()) ?? 0,
      rackLocation: _rackCtrl.text,
      category: _categoryCtrl.text,
      isActive: _isActive,
      openingStock: _isEditing
          ? 0
          : (int.tryParse(_openingCtrl.text.trim()) ?? 0),
    );

    setState(() => _saving = true);
    try {
      await ref.read(medicineNotifierProvider.notifier).saveMedicine(draft);
      if (mounted) context.pop();
    } on ValidationException catch (error) {
      _snack(error.message);
    } catch (error) {
      _snack('Could not save medicine: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Medicines may still be loading when the form opens; prefill once ready.
    ref.listen<AsyncValue<List<Medicine>>>(medicineNotifierProvider, (_, next) {
      _prefillFrom(next.value);
    });

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _buildHeader(),
          const SizedBox(height: 18),
          _SectionCard(
            title: 'Identity',
            subtitle: 'How the medicine is named and recognised on the shelf.',
            fields: _grid([
              AppTextField(
                controller: _nameCtrl,
                label: 'Medicine name *',
                prefixIcon: Icons.medication_outlined,
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Medicine name is required'
                    : null,
              ),
              AppTextField(
                controller: _brandCtrl,
                label: 'Brand name',
                prefixIcon: Icons.local_pharmacy_outlined,
              ),
              AppTextField(
                controller: _genericCtrl,
                label: 'Generic name',
                prefixIcon: Icons.science_outlined,
              ),
              AppTextField(
                controller: _manufacturerCtrl,
                label: 'Manufacturer',
                prefixIcon: Icons.factory_outlined,
              ),
              AppTextField(
                controller: _strengthCtrl,
                label: 'Strength',
                hint: 'e.g. 500 mg',
                prefixIcon: Icons.fitness_center,
              ),
              _DropdownField<String>(
                label: 'Dosage form',
                value: _dosageForm ?? _notSpecified,
                items: [_notSpecified, ...MedicineDraft.dosageForms],
                onChanged: (value) => setState(
                  () => _dosageForm = value == _notSpecified ? null : value,
                ),
              ),
              AppTextField(
                controller: _categoryCtrl,
                label: 'Category',
                hint: 'e.g. Antibiotic',
                prefixIcon: Icons.category_outlined,
              ),
              AppTextField(
                controller: _skuCtrl,
                label: 'Internal code / SKU',
                prefixIcon: Icons.qr_code_2,
              ),
            ]),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            title: 'Packing, tax & identification',
            subtitle: 'Pack size, GST slab, HSN and barcode used on invoices.',
            fields: _grid([
              AppTextField(
                controller: _packCtrl,
                label: 'Pack size',
                hint: 'e.g. 1 x 15',
                prefixIcon: Icons.inventory_2_outlined,
              ),
              _DropdownField<String>(
                label: 'Sale unit',
                value: _saleUnit ?? _notSpecified,
                items: [_notSpecified, ...MedicineDraft.saleUnits],
                onChanged: (value) => setState(
                  () => _saleUnit = value == _notSpecified ? null : value,
                ),
              ),
              AppTextField(
                controller: _hsnCtrl,
                label: 'HSN code',
                hint: '4–8 digits',
                keyboardType: TextInputType.number,
                prefixIcon: Icons.receipt_long_outlined,
                validator: (v) {
                  final text = v?.trim() ?? '';
                  if (text.isEmpty) return null;
                  return RegExp(r'^\d{4,8}$').hasMatch(text)
                      ? null
                      : 'HSN must be 4–8 digits';
                },
              ),
              _DropdownField<int>(
                label: 'GST rate',
                value: _gstRate,
                items: MedicineDraft.gstRates,
                labelOf: (rate) => '$rate%',
                onChanged: (value) => setState(() => _gstRate = value ?? 12),
              ),
              AppTextField(
                controller: _barcodeCtrl,
                label: 'Barcode',
                hint: 'Scan or type the pack barcode',
                prefixIcon: Icons.qr_code_scanner,
                validator: (v) {
                  final text = v?.trim() ?? '';
                  if (text.isEmpty) return null;
                  return RegExp(r'^[A-Za-z0-9._-]{4,32}$').hasMatch(text)
                      ? null
                      : '4–32 letters, digits, dots, dashes or underscores';
                },
              ),
            ]),
            footer: Column(
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _prescriptionRequired,
                  onChanged: (value) =>
                      setState(() => _prescriptionRequired = value),
                  title: const Text('Prescription required'),
                  subtitle: Text(
                    'Flags the medicine in billing so Rx sales can be verified.',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.tokens.textMuted,
                    ),
                  ),
                ),
                if (_isEditing)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _isActive,
                    onChanged: (value) => setState(() => _isActive = value),
                    title: const Text('Active'),
                    subtitle: Text(
                      'Inactive medicines stay in history but cannot be sold.',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.tokens.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            title: 'Pricing & storage',
            subtitle:
                'Selling price is GST-inclusive; purchase price is pre-tax.',
            fields: _grid([
              AppTextField(
                controller: _sellCtrl,
                label: 'Selling price (incl. GST) *',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                prefixIcon: Icons.sell_outlined,
                validator: (v) =>
                    _parseCents(v) == null ? 'Valid price required' : null,
              ),
              AppTextField(
                controller: _mrpCtrl,
                label: 'MRP',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                prefixIcon: Icons.price_change_outlined,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return null;
                  return _parseCents(v) == null ? 'Valid amount' : null;
                },
              ),
              AppTextField(
                controller: _purchaseCtrl,
                label: 'Purchase price (pre-tax)',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                prefixIcon: Icons.shopping_bag_outlined,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return null;
                  return _parseCents(v) == null ? 'Valid amount' : null;
                },
              ),
              AppTextField(
                controller: _minStockCtrl,
                label: 'Minimum stock level',
                keyboardType: TextInputType.number,
                prefixIcon: Icons.warning_amber_outlined,
                validator: (v) {
                  final parsed = int.tryParse(v?.trim() ?? '');
                  if (parsed == null || parsed < 0) {
                    return 'Valid quantity required';
                  }
                  return null;
                },
              ),
              AppTextField(
                controller: _rackCtrl,
                label: 'Rack / shelf location',
                hint: 'e.g. A1, fridge',
                prefixIcon: Icons.shelves,
              ),
              if (!_isEditing)
                AppTextField(
                  controller: _openingCtrl,
                  label: 'Opening stock (optional)',
                  hint: 'Units on hand today',
                  keyboardType: TextInputType.number,
                  prefixIcon: Icons.add_box_outlined,
                  validator: (v) {
                    final text = v?.trim() ?? '';
                    if (text.isEmpty) return null;
                    final parsed = int.tryParse(text);
                    return parsed == null || parsed < 0
                        ? 'Valid quantity required'
                        : null;
                  },
                ),
            ]),
            footer: _isEditing && _existing != null
                ? _StockSummary(medicine: _existing!)
                : null,
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              AppButton(
                text: _isEditing ? 'Save changes' : 'Add medicine',
                icon: Icons.save_outlined,
                loading: _saving,
                onPressed: _save,
              ),
              const SizedBox(width: 10),
              AppButton(
                text: 'Cancel',
                outlined: true,
                onPressed: () => context.pop(),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (context.canPop())
          TextButton.icon(
            onPressed: () => context.pop(),
            icon: const Icon(Icons.arrow_back, size: 16),
            label: const Text('Back to medicines'),
            style: TextButton.styleFrom(
              foregroundColor: tokens.textSecondary,
              padding: EdgeInsets.zero,
              alignment: Alignment.centerLeft,
            ),
          ),
        const SizedBox(height: 4),
        Text(
          _isEditing ? 'Edit medicine' : 'Add medicine',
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
          'Product master details used by billing, purchasing and stock reports.',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: tokens.textSecondary,
          ),
        ),
      ],
    );
  }

  /// Two-column field grid on wide screens, single column on phones.
  Widget _grid(List<Widget> fields) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 600) {
          return Column(
            children: [
              for (var i = 0; i < fields.length; i++) ...[
                fields[i],
                if (i != fields.length - 1) const SizedBox(height: 12),
              ],
            ],
          );
        }
        final rows = <Widget>[];
        for (var i = 0; i < fields.length; i += 2) {
          rows.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: fields[i]),
                  const SizedBox(width: 12),
                  Expanded(
                    child: i + 1 < fields.length
                        ? fields[i + 1]
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        }
        return Column(children: rows);
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.fields,
    this.footer,
  });

  final String title;
  final String subtitle;
  final Widget fields;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
        boxShadow: tokens.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: tokens.textPrimary,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: tokens.textMuted,
            ),
          ),
          const SizedBox(height: 16),
          fields,
          if (footer != null) ...[footer!],
        ],
      ),
    );
  }
}

class _DropdownField<T> extends StatelessWidget {
  const _DropdownField({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.labelOf,
  });

  final String label;
  final T value;
  final List<T> items;
  final ValueChanged<T?> onChanged;
  final String Function(T value)? labelOf;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          isDense: true,
          value: value,
          items: [
            for (final item in items)
              DropdownMenuItem<T>(
                value: item,
                child: Text(labelOf?.call(item) ?? '$item'),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _StockSummary extends StatelessWidget {
  const _StockSummary({required this.medicine});

  final Medicine medicine;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.primary.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Icon(Icons.inventory_2_outlined, size: 18, color: tokens.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Current stock: ${medicine.stock} units '
              '(value ${CurrencyUtils.format(medicine.sellPriceCents * medicine.stock)} at selling price). '
              'Stock changes are recorded through batches and adjustments in Inventory.',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: tokens.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
