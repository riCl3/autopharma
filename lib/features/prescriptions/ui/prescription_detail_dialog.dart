import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import 'package:autopharma/core/data/attachment_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/status_pill.dart';
import 'package:autopharma/features/customers/domain/customer_notifier.dart';
import 'package:autopharma/features/prescriptions/domain/prescription_notifier.dart';

/// Displays a prescription record with image preview / file open, linked bill,
/// and pharmacist verification action.
Future<void> showPrescriptionDetailDialog(
  BuildContext context, {
  required Prescription prescription,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PrescriptionDetailDialog(prescription: prescription),
  );
}

class _PrescriptionDetailDialog extends ConsumerStatefulWidget {
  const _PrescriptionDetailDialog({required this.prescription});

  final Prescription prescription;

  @override
  ConsumerState<_PrescriptionDetailDialog> createState() =>
      _PrescriptionDetailDialogState();
}

class _PrescriptionDetailDialogState
    extends ConsumerState<_PrescriptionDetailDialog> {
  late Prescription _rx;
  final _verifierCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _rx = widget.prescription;
  }

  @override
  void dispose() {
    _verifierCtrl.dispose();
    super.dispose();
  }

  bool _isImage(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg');
  }

  Future<void> _verify() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await ref
          .read(prescriptionNotifierProvider.notifier)
          .verifyPrescription(_rx.id, verifiedBy: _verifierCtrl.text);
      if (mounted) {
        setState(() {
          _rx = updated;
          _busy = false;
        });
      }
    } on ValidationException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _attachFile() async {
    const service = AttachmentService();
    String? source = await service.pickFilePath(
      filter:
          'Prescriptions (*.pdf;*.png;*.jpg;*.jpeg)|*.pdf;*.png;*.jpg;*.jpeg|All files (*.*)|*.*',
      title: 'Select prescription file',
    );
    if (source == null && mounted) {
      final ctrl = TextEditingController();
      source = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Attach prescription file'),
          content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(labelText: 'File path'),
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
    if (source == null || source.trim().isEmpty || !mounted) return;
    try {
      final stored = await service.copyPrescriptionAttachment(
        source,
        prefix: _rx.rxNumber.replaceAll('/', '-'),
      );
      await ref
          .read(prescriptionNotifierProvider.notifier)
          .setAttachmentPath(_rx.id, stored);
      final fresh = await ref
          .read(prescriptionRepositoryProvider)
          .getById(_rx.id);
      if (mounted && fresh != null) setState(() => _rx = fresh);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not attach file: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final customers =
        ref.watch(customerNotifierProvider).value ?? const <Customer>[];
    final customer = _rx.customerId == null
        ? null
        : customers.where((c) => c.id == _rx.customerId).firstOrNull;
    final path = _rx.attachmentPath;
    final fileExists = path != null && File(path).existsSync();

    return Dialog(
      backgroundColor: tokens.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 740),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _rx.rxNumber,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: tokens.textPrimary,
                          ),
                        ),
                        Text(
                          dates.DateUtils.display(_rx.rxDate),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  StatusPill(
                    label: _rx.verified ? 'Verified' : 'Pending verification',
                    color: _rx.verified ? tokens.success : tokens.warning,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Patient: ${_rx.patientName}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (customer != null)
                InkWell(
                  onTap: () {
                    Navigator.of(context).pop();
                    context.push('/customers/${customer.id}');
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      'Customer: ${customer.name}${customer.phone != null ? ' (${customer.phone})' : ''}',
                      style: TextStyle(
                        color: tokens.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              if (_rx.doctorName != null) Text('Doctor: ${_rx.doctorName}'),
              if (_rx.saleId != null)
                InkWell(
                  onTap: () {
                    Navigator.of(context).pop();
                    context.push('/sales/detail/${_rx.saleId}');
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      'View linked bill →',
                      style: TextStyle(
                        color: tokens.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              if (_rx.notes != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Notes: ${_rx.notes}',
                  style: TextStyle(color: tokens.textSecondary),
                ),
              ],
              const SizedBox(height: 14),
              if (path != null) ...[
                Row(
                  children: [
                    const Icon(Icons.attach_file, size: 17),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        p.basename(path),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          const AttachmentService().openAttachment(path),
                      child: const Text('Open'),
                    ),
                    TextButton(
                      onPressed: _attachFile,
                      child: const Text('Replace'),
                    ),
                  ],
                ),
                if (fileExists && _isImage(path))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(
                        File(path),
                        height: 220,
                        width: double.infinity,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
              ] else
                OutlinedButton.icon(
                  onPressed: _attachFile,
                  icon: const Icon(Icons.upload_file_outlined, size: 17),
                  label: const Text('Attach prescription file'),
                ),
              const SizedBox(height: 14),
              if (_rx.verified)
                Text(
                  'Verified by ${_rx.verifiedBy ?? 'Pharmacist'}'
                  '${_rx.verifiedAt != null ? ' on ${dates.DateUtils.displayTime(_rx.verifiedAt!)}' : ''}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.success,
                  ),
                )
              else ...[
                const Divider(),
                const SizedBox(height: 8),
                const Text(
                  'Pharmacist verification',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _verifierCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Pharmacist name / initials',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: _busy ? null : _verify,
                      child: const Text('Verify'),
                    ),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: tokens.danger)),
              ],
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
