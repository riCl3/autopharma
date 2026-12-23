import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/features/purchases/domain/purchase_notifier.dart';
import 'package:autopharma/features/suppliers/domain/supplier_draft.dart';

/// Records a payment against one purchase (plan P4-P8): writes the
/// supplier payment and advances the purchase paid total atomically.
Future<void> showPurchasePaymentDialog(
  BuildContext context, {
  required String purchaseId,
  required int dueCents,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        _PurchasePaymentDialog(purchaseId: purchaseId, dueCents: dueCents),
  );
}

class _PurchasePaymentDialog extends ConsumerStatefulWidget {
  const _PurchasePaymentDialog({
    required this.purchaseId,
    required this.dueCents,
  });

  final String purchaseId;
  final int dueCents;

  @override
  ConsumerState<_PurchasePaymentDialog> createState() =>
      _PurchasePaymentDialogState();
}

class _PurchasePaymentDialogState
    extends ConsumerState<_PurchasePaymentDialog> {
  late final _amountCtrl = TextEditingController(
    text: (widget.dueCents / 100).toStringAsFixed(2),
  );
  final _referenceCtrl = TextEditingController();
  String _mode = SupplierPaymentModes.bank;
  DateTime _date = DateTime.now();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _referenceCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final rupees = double.tryParse(_amountCtrl.text.trim());
    if (rupees == null || rupees <= 0) {
      setState(() => _error = 'Enter an amount greater than zero');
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
          .read(purchaseNotifierProvider.notifier)
          .recordPurchasePayment(
            purchaseId: widget.purchaseId,
            amountCents: (rupees * 100).round(),
            mode: _mode,
            date: _date,
            reference: _referenceCtrl.text.trim().isEmpty
                ? null
                : _referenceCtrl.text.trim(),
          );
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('Payment recorded')));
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
    return Dialog(
      backgroundColor: tokens.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pay purchase',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Amount (₹)'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _mode,
                decoration: const InputDecoration(labelText: 'Mode'),
                items: [
                  for (final mode in SupplierPaymentModes.all)
                    DropdownMenuItem(
                      value: mode,
                      child: Text(SupplierPaymentModes.label(mode)),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _mode = v ?? _mode),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: _saving
                    ? null
                    : () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null && mounted) {
                          setState(() => _date = picked);
                        }
                      },
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Date'),
                  child: Text(dates.DateUtils.display(_date)),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _referenceCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reference (optional)',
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
                      label: Text(_saving ? 'Saving…' : 'Record payment'),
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
