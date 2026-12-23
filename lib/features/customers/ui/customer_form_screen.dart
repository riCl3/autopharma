import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_card.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/app_text_field.dart';
import 'package:autopharma/features/customers/domain/customer_notifier.dart';

class CustomerFormScreen extends ConsumerStatefulWidget {
  final String? customerId;

  const CustomerFormScreen({super.key, this.customerId});

  @override
  ConsumerState<CustomerFormScreen> createState() => _CustomerFormScreenState();
}

class _CustomerFormScreenState extends ConsumerState<CustomerFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _gstinCtrl = TextEditingController();
  final _openingCtrl = TextEditingController(text: '0');
  bool _prefilled = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _prefill(ref.read(customerNotifierProvider).value);
    });
  }

  void _prefill(List<Customer>? list) {
    if (_prefilled || widget.customerId == null || list == null) return;
    final c = list.where((x) => x.id == widget.customerId).firstOrNull;
    if (c == null) return;
    _prefilled = true;
    _nameCtrl.text = c.name;
    _phoneCtrl.text = c.phone ?? '';
    _emailCtrl.text = c.email ?? '';
    _addressCtrl.text = c.address ?? '';
    _gstinCtrl.text = c.gstin ?? '';
    _openingCtrl.text = (c.openingBalanceCents / 100).toStringAsFixed(2);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _gstinCtrl.dispose();
    _openingCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final openingRupees = double.tryParse(_openingCtrl.text.trim()) ?? 0;
    final openingCents = (openingRupees * 100).round();

    setState(() => _saving = true);
    final notifier = ref.read(customerNotifierProvider.notifier);
    try {
      await notifier.saveCustomer(
        id: widget.customerId ?? '',
        name: _nameCtrl.text,
        phone: _phoneCtrl.text,
        email: _emailCtrl.text,
        address: _addressCtrl.text,
        gstin: _gstinCtrl.text,
        openingBalanceCents: openingCents,
      );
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
          content: Text(e.toString()),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<List<Customer>>>(customerNotifierProvider, (_, next) {
      _prefill(next.value);
    });

    return AppScaffold(
      title: widget.customerId == null ? 'Add Customer' : 'Edit Customer',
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
                    label: 'Customer Name',
                    prefixIcon: Icons.person,
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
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
                    controller: _gstinCtrl,
                    label: 'GSTIN (optional)',
                    hint: '15-character GSTIN when applicable',
                    prefixIcon: Icons.receipt_long_outlined,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _openingCtrl,
                    label: 'Opening Balance (₹)',
                    hint: 'Positive = customer owes, negative = credit',
                    prefixIcon: Icons.account_balance_wallet_outlined,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _addressCtrl,
                    label: 'Address',
                    prefixIcon: Icons.location_on,
                    maxLines: 2,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            AppButton(
              text: _saving
                  ? 'Saving…'
                  : (widget.customerId == null
                        ? 'Add Customer'
                        : 'Save Changes'),
              icon: Icons.save,
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
