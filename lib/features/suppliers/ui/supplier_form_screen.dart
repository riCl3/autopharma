import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_card.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/app_text_field.dart';
import 'package:autopharma/features/suppliers/domain/supplier_draft.dart';
import 'package:autopharma/features/suppliers/domain/supplier_notifier.dart';

/// Supplier create/edit form (plan S3).
class SupplierFormScreen extends ConsumerStatefulWidget {
  final String? supplierId;

  const SupplierFormScreen({super.key, this.supplierId});

  @override
  ConsumerState<SupplierFormScreen> createState() => _SupplierFormScreenState();
}

class _SupplierFormScreenState extends ConsumerState<SupplierFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _gstinCtrl = TextEditingController();
  final _creditLimitCtrl = TextEditingController();
  final _termsCtrl = TextEditingController(text: '30');
  final _openingCtrl = TextEditingController(text: '0');
  bool _isActive = true;
  bool _prefilled = false;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _contactCtrl,
      _phoneCtrl,
      _emailCtrl,
      _addressCtrl,
      _gstinCtrl,
      _creditLimitCtrl,
      _termsCtrl,
      _openingCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _prefill(Supplier supplier) {
    _nameCtrl.text = supplier.name;
    _contactCtrl.text = supplier.contactPerson ?? '';
    _phoneCtrl.text = supplier.phone ?? '';
    _emailCtrl.text = supplier.email ?? '';
    _addressCtrl.text = supplier.address ?? '';
    _gstinCtrl.text = supplier.gstin ?? '';
    _creditLimitCtrl.text = supplier.creditLimitCents == null
        ? ''
        : (supplier.creditLimitCents! / 100).toStringAsFixed(2);
    _termsCtrl.text = '${supplier.paymentTermsDays}';
    _openingCtrl.text = (supplier.openingBalanceCents / 100).toStringAsFixed(2);
    _isActive = supplier.isActive;
    _prefilled = true;
  }

  int? _parsePaise(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final value = double.tryParse(trimmed);
    return value == null ? null : (value * 100).round();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final draft = SupplierDraft(
        id: widget.supplierId ?? '',
        name: _nameCtrl.text,
        contactPerson: _contactCtrl.text,
        phone: _phoneCtrl.text,
        email: _emailCtrl.text,
        address: _addressCtrl.text,
        gstin: _gstinCtrl.text,
        creditLimitCents: _parsePaise(_creditLimitCtrl.text),
        paymentTermsDays: int.tryParse(_termsCtrl.text.trim()) ?? 30,
        openingBalanceCents: _parsePaise(_openingCtrl.text) ?? 0,
        isActive: _isActive,
      );
      await ref.read(supplierNotifierProvider.notifier).saveSupplier(draft);
      if (mounted) context.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save supplier: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.supplierId;
    if (id != null && !_prefilled) {
      final suppliers = ref.watch(supplierNotifierProvider).value;
      final supplier = suppliers?.where((s) => s.id == id).firstOrNull;
      if (supplier != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_prefilled) {
            setState(() => _prefill(supplier));
          }
        });
      }
    }

    return AppScaffold(
      title: id == null ? 'Add Supplier' : 'Edit Supplier',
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
                    label: 'Supplier Name',
                    prefixIcon: Icons.business,
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _contactCtrl,
                    label: 'Contact Person',
                    prefixIcon: Icons.person,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _phoneCtrl,
                    label: 'Phone',
                    prefixIcon: Icons.phone,
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _emailCtrl,
                    label: 'Email',
                    prefixIcon: Icons.email,
                    keyboardType: TextInputType.emailAddress,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _addressCtrl,
                    label: 'Address',
                    prefixIcon: Icons.location_on,
                    maxLines: 2,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _gstinCtrl,
                    label: 'GSTIN (optional)',
                    prefixIcon: Icons.badge_outlined,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            AppCard(
              child: Column(
                children: [
                  AppTextField(
                    controller: _creditLimitCtrl,
                    label: 'Credit limit (₹, blank = no limit)',
                    prefixIcon: Icons.credit_card,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _termsCtrl,
                    label: 'Payment terms (days)',
                    prefixIcon: Icons.calendar_month,
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _openingCtrl,
                    label: 'Opening balance owed (₹)',
                    prefixIcon: Icons.account_balance_wallet,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: const Text('Active'),
                    subtitle: const Text(
                      'Inactive suppliers are hidden from new purchases',
                    ),
                    value: _isActive,
                    onChanged: _saving
                        ? null
                        : (v) => setState(() => _isActive = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            AppButton(
              text: _saving
                  ? 'Saving…'
                  : (id == null ? 'Add Supplier' : 'Save Changes'),
              icon: Icons.save,
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
