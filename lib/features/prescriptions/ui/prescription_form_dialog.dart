import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:autopharma/core/data/attachment_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/features/customers/domain/customer_notifier.dart';
import 'package:autopharma/features/prescriptions/data/prescription_repository.dart';
import 'package:autopharma/features/prescriptions/domain/prescription_notifier.dart';

/// Opens a dialog to record & upload a new prescription, optionally pre-linked
/// to a customer or sale. Returns the created [Prescription] or null.
Future<Prescription?> showPrescriptionFormDialog(
  BuildContext context, {
  String? initialCustomerId,
  String? initialPatientName,
  String? saleId,
}) {
  return showDialog<Prescription?>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PrescriptionFormDialog(
      initialCustomerId: initialCustomerId,
      initialPatientName: initialPatientName,
      saleId: saleId,
    ),
  );
}

class _PrescriptionFormDialog extends ConsumerStatefulWidget {
  const _PrescriptionFormDialog({
    this.initialCustomerId,
    this.initialPatientName,
    this.saleId,
  });

  final String? initialCustomerId;
  final String? initialPatientName;
  final String? saleId;

  @override
  ConsumerState<_PrescriptionFormDialog> createState() =>
      _PrescriptionFormDialogState();
}

class _PrescriptionFormDialogState
    extends ConsumerState<_PrescriptionFormDialog> {
  final _patientCtrl = TextEditingController();
  final _doctorCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _verifiedByCtrl = TextEditingController();

  String? _customerId;
  DateTime _rxDate = DateTime.now();
  String? _attachmentSourcePath;
  bool _verified = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _customerId = widget.initialCustomerId;
    if (widget.initialPatientName != null) {
      _patientCtrl.text = widget.initialPatientName!;
    }
  }

  @override
  void dispose() {
    _patientCtrl.dispose();
    _doctorCtrl.dispose();
    _notesCtrl.dispose();
    _verifiedByCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _rxDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() => _rxDate = picked);
  }

  Future<void> _pickAttachment() async {
    const service = AttachmentService();
    String? source = await service.pickFilePath(
      filter:
          'Prescriptions (*.pdf;*.png;*.jpg;*.jpeg)|*.pdf;*.png;*.jpg;*.jpeg|All files (*.*)|*.*',
      title: 'Select prescription file',
    );
    if (source == null && mounted) {
      final ctrl = TextEditingController(text: _attachmentSourcePath ?? '');
      source = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Attach prescription file'),
          content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              labelText: 'File path (image / PDF)',
              hintText: r'C:\path\to\rx.jpg',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(ctrl.text.trim()),
              child: const Text('Attach'),
            ),
          ],
        ),
      );
    }
    if (source != null && source.trim().isNotEmpty && mounted) {
      setState(() => _attachmentSourcePath = source!.trim());
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      String? storedPath;
      if (_attachmentSourcePath != null &&
          _attachmentSourcePath!.trim().isNotEmpty) {
        storedPath = await const AttachmentService()
            .copyPrescriptionAttachment(_attachmentSourcePath!);
      }
      final created = await ref
          .read(prescriptionNotifierProvider.notifier)
          .createPrescription(
            CreatePrescriptionInput(
              customerId: _customerId,
              patientName: _patientCtrl.text,
              doctorName: _doctorCtrl.text,
              rxDate: _rxDate,
              saleId: widget.saleId,
              attachmentPath: storedPath,
              notes: _notesCtrl.text,
              verified: _verified,
              verifiedBy: _verified ? _verifiedByCtrl.text : null,
            ),
          );
      if (mounted) Navigator.of(context).pop(created);
    } on ValidationException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save prescription: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final customers =
        ref.watch(customerNotifierProvider).value ?? const <Customer>[];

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
                'New prescription record',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String?>(
                initialValue: customers.any((c) => c.id == _customerId)
                    ? _customerId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Customer (optional)',
                ),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Walk-in / not linked'),
                  ),
                  for (final c in customers)
                    DropdownMenuItem(
                      value: c.id,
                      child: Text(
                        c.phone != null ? '${c.name} (${c.phone})' : c.name,
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        setState(() {
                          _customerId = v;
                          if (v != null && _patientCtrl.text.trim().isEmpty) {
                            final cust = customers
                                .where((c) => c.id == v)
                                .firstOrNull;
                            if (cust != null) _patientCtrl.text = cust.name;
                          }
                        });
                      },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _patientCtrl,
                decoration: const InputDecoration(labelText: 'Patient name *'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _doctorCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Doctor name (optional)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: _saving ? null : _pickDate,
                      child: InputDecorator(
                        decoration: const InputDecoration(labelText: 'Rx date'),
                        child: Text(dates.DateUtils.display(_rxDate)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Prescription scan / PDF (optional)',
                      ),
                      child: Text(
                        _attachmentSourcePath == null
                            ? 'No file attached'
                            : p.basename(_attachmentSourcePath!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _pickAttachment,
                    icon: const Icon(Icons.upload_file_outlined, size: 17),
                    label: Text(
                      _attachmentSourcePath == null ? 'Attach' : 'Change',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Notes / dosage instructions (optional)',
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _verified,
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _verified = v),
                title: const Text('Pharmacist verified'),
                subtitle: const Text(
                  'Confirm prescription authenticity and Schedule H/H1 check',
                ),
              ),
              if (_verified) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _verifiedByCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Verified by (pharmacist name / initials) *',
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
                          : () => Navigator.of(context).pop(null),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: const Icon(Icons.save_outlined, size: 17),
                      label: Text(_saving ? 'Saving…' : 'Save Prescription'),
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
