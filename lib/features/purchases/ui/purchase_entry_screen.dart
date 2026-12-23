import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import 'package:autopharma/core/data/attachment_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/utils/gst_utils.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_card.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/inventory/ui/medicine_picker_field.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/purchases/domain/purchase_notifier.dart';
import 'package:autopharma/features/suppliers/domain/supplier_draft.dart';
import 'package:autopharma/features/suppliers/domain/supplier_notifier.dart';

class _ItemRow {
  Medicine? medicine;
  String? purchaseOrderItemId;
  final batchCtrl = TextEditingController();
  final qtyCtrl = TextEditingController(text: '1');
  final freeCtrl = TextEditingController(text: '0');
  final rateCtrl = TextEditingController();
  final discountCtrl = TextEditingController(text: '0');
  int gstRate = 12;
  DateTime? manufacturingDate;
  DateTime? expiryDate;

  void dispose() {
    batchCtrl.dispose();
    qtyCtrl.dispose();
    freeCtrl.dispose();
    rateCtrl.dispose();
    discountCtrl.dispose();
  }

  int _int(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;
  int _paise(TextEditingController c) {
    final v = double.tryParse(c.text.trim());
    return v == null ? 0 : (v * 100).round();
  }

  GstLineInput toGstLine() => GstLineInput(
    amountCents: _int(qtyCtrl) * _paise(rateCtrl),
    discountCents: _paise(discountCtrl),
    gstRate: gstRate,
    inclusive: false,
  );

  PurchaseItemInput toInput() => PurchaseItemInput(
    medicineId: medicine!.id,
    batchNumber: batchCtrl.text,
    quantity: _int(qtyCtrl),
    freeQuantity: _int(freeCtrl),
    rateCents: _paise(rateCtrl),
    discountCents: _paise(discountCtrl),
    gstRate: gstRate,
    manufacturingDate: manufacturingDate,
    expiryDate: expiryDate,
    purchaseOrderItemId: purchaseOrderItemId,
  );
}

/// Purchase entry (plan P4-P4): supplier, invoice details, editable item
/// grid with fuzzy medicine search, live GST totals, initial payment,
/// optional PO prefill and supplier invoice attachment.
class PurchaseEntryScreen extends ConsumerStatefulWidget {
  const PurchaseEntryScreen({super.key, this.purchaseOrderId});

  final String? purchaseOrderId;

  @override
  ConsumerState<PurchaseEntryScreen> createState() =>
      _PurchaseEntryScreenState();
}

class _PurchaseEntryScreenState extends ConsumerState<PurchaseEntryScreen> {
  final _invoiceNoCtrl = TextEditingController();
  final _paidCtrl = TextEditingController(text: '0');
  String? _supplierId;
  String _paymentMode = SupplierPaymentModes.cash;
  DateTime _invoiceDate = DateTime.now();
  DateTime? _dueDate;
  String? _attachmentSourcePath;
  PurchaseOrder? _purchaseOrder;
  final List<_ItemRow> _items = [_ItemRow()];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.purchaseOrderId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadOrder());
    }
  }

  Future<void> _loadOrder() async {
    final orderId = widget.purchaseOrderId;
    if (orderId == null) return;
    final repo = ref.read(purchaseRepositoryProvider);
    final orders = await repo.getPurchaseOrders();
    final order = orders.where((o) => o.id == orderId).firstOrNull;
    if (order == null || !mounted) return;
    final orderItems = await repo.getPurchaseOrderItems(orderId);
    final medicines = await ref.read(medicineNotifierProvider.future);
    final medById = {for (final m in medicines) m.id: m};
    final rows = <_ItemRow>[];
    for (final oi in orderItems) {
      final remaining = oi.quantity - oi.receivedQuantity;
      if (remaining <= 0) continue;
      final med = medById[oi.medicineId];
      if (med == null) continue;
      final row = _ItemRow()
        ..medicine = med
        ..purchaseOrderItemId = oi.id
        ..qtyCtrl.text = '$remaining'
        ..gstRate = oi.gstRate ?? med.gstRate;
      final rate = oi.rateCents ?? med.purchasePriceCents;
      if (rate != null) {
        row.rateCtrl.text = (rate / 100).toStringAsFixed(2);
      }
      rows.add(row);
    }
    if (!mounted) return;
    setState(() {
      _purchaseOrder = order;
      _supplierId = order.supplierId;
      if (rows.isNotEmpty) {
        for (final r in _items) {
          r.dispose();
        }
        _items
          ..clear()
          ..addAll(rows);
      }
    });
  }

  Future<void> _pickAttachment() async {
    final picked = await const AttachmentService().pickFilePath();
    if (picked != null && mounted) {
      setState(() => _attachmentSourcePath = picked);
      return;
    }
    if (!mounted) return;
    final ctrl = TextEditingController(text: _attachmentSourcePath ?? '');
    final entered = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Attach supplier invoice'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Invoice file path (PDF / image)',
            hintText: r'C:\path\to\invoice.pdf',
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
    if (entered != null && entered.isNotEmpty && mounted) {
      setState(() => _attachmentSourcePath = entered);
    }
  }

  @override
  void dispose() {
    _invoiceNoCtrl.dispose();
    _paidCtrl.dispose();
    for (final row in _items) {
      row.dispose();
    }
    super.dispose();
  }

  GstTotals _currentTotals() {
    try {
      return GstUtils.buildTotals([
        for (final row in _items)
          if (row.medicine != null) row.toGstLine(),
      ]);
    } catch (_) {
      return GstUtils.buildTotals(const []);
    }
  }

  Future<void> _pickDate({required bool invoice}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: invoice ? _invoiceDate : (_dueDate ?? DateTime.now()),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (invoice) {
        _invoiceDate = picked;
      } else {
        _dueDate = picked;
      }
    });
  }

  Future<void> _save() async {
    final supplierId = _supplierId;
    if (supplierId == null) {
      setState(() => _error = 'Select a supplier');
      return;
    }
    if (_items.any((r) => r.medicine == null)) {
      setState(() => _error = 'Select a medicine for every item row');
      return;
    }
    final paidRupees = double.tryParse(_paidCtrl.text.trim()) ?? 0;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      String? storedAttachment;
      if (_attachmentSourcePath != null &&
          _attachmentSourcePath!.trim().isNotEmpty) {
        storedAttachment = await const AttachmentService()
            .copyPurchaseAttachment(_attachmentSourcePath!);
      }
      final purchase = await ref
          .read(purchaseNotifierProvider.notifier)
          .createPurchase(
            CreatePurchaseInput(
              supplierId: supplierId,
              purchaseOrderId: _purchaseOrder?.id,
              invoiceNo: _invoiceNoCtrl.text.trim().isEmpty
                  ? null
                  : _invoiceNoCtrl.text.trim(),
              invoiceDate: _invoiceDate,
              dueDate: _dueDate,
              paidCents: (paidRupees * 100).round(),
              paymentMode: _paymentMode,
              attachmentPath: storedAttachment,
              items: [for (final row in _items) row.toInput()],
            ),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Purchase ${purchase.docNumber} saved')),
      );
      context.pop();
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
        _error = 'Could not save purchase: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final suppliers =
        ref.watch(supplierNotifierProvider).value ?? const <Supplier>[];
    final medicines =
        (ref.watch(medicineNotifierProvider).value ?? const <Medicine>[])
            .where((m) => m.isActive)
            .toList();
    final activeSuppliers = suppliers.where((s) => s.isActive).toList();
    _supplierId ??= activeSuppliers.firstOrNull?.id;

    final totals = _currentTotals();

    return AppScaffold(
      title: _purchaseOrder == null
          ? 'New Purchase'
          : 'Receive ${_purchaseOrder!.docNumber}',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_purchaseOrder != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Receiving items against purchase order ${_purchaseOrder!.docNumber}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: tokens.primary,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          AppCard(
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _supplierId,
                  decoration: const InputDecoration(labelText: 'Supplier'),
                  isExpanded: true,
                  items: [
                    for (final s in activeSuppliers)
                      DropdownMenuItem(value: s.id, child: Text(s.name)),
                  ],
                  onChanged: _saving || _purchaseOrder != null
                      ? null
                      : (v) => setState(() => _supplierId = v),
                  validator: (v) => v == null ? 'Select a supplier' : null,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _invoiceNoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Supplier invoice no. (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: _saving ? null : () => _pickDate(invoice: true),
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Invoice date',
                          ),
                          child: Text(dates.DateUtils.display(_invoiceDate)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InkWell(
                        onTap: _saving ? null : () => _pickDate(invoice: false),
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Due date (optional)',
                          ),
                          child: Text(
                            _dueDate == null
                                ? 'Not set'
                                : dates.DateUtils.display(_dueDate!),
                          ),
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
                          labelText: 'Supplier invoice attachment (optional)',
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
                      icon: const Icon(Icons.attach_file, size: 17),
                      label: Text(
                        _attachmentSourcePath == null ? 'Attach' : 'Change',
                      ),
                    ),
                    if (_attachmentSourcePath != null)
                      IconButton(
                        tooltip: 'Remove attachment',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: _saving
                            ? null
                            : () => setState(() => _attachmentSourcePath = null),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < _items.length; i++) ...[
            _buildItemCard(i, medicines, tokens),
            const SizedBox(height: 12),
          ],
          OutlinedButton.icon(
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add item'),
            onPressed: _saving
                ? null
                : () => setState(() => _items.add(_ItemRow())),
          ),
          const SizedBox(height: 16),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _totalRow(context, 'Taxable value', totals.taxableCents),
                _totalRow(context, 'Discount', -totals.discountCents),
                _totalRow(context, 'GST', totals.taxCents),
                const Divider(height: 20),
                _totalRow(
                  context,
                  'Total payable',
                  totals.grossCents,
                  bold: true,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _paidCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Paid now (₹)',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _paymentMode,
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
                            : (v) => setState(
                                () => _paymentMode = v ?? _paymentMode,
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.danger,
              ),
            ),
          ],
          const SizedBox(height: 20),
          AppButton(
            text: _saving ? 'Saving…' : 'Save purchase',
            icon: Icons.save,
            onPressed: _saving ? null : _save,
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _totalRow(
    BuildContext context,
    String label,
    int cents, {
    bool bold = false,
  }) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              color: bold ? tokens.textPrimary : tokens.textSecondary,
            ),
          ),
          Text(
            CurrencyUtils.format(cents),
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: tokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemCard(int index, List<Medicine> medicines, AppTokens tokens) {
    final row = _items[index];
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Item ${index + 1}',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
              const Spacer(),
              if (_items.length > 1)
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: _saving
                      ? null
                      : () => setState(() => _items.removeAt(index).dispose()),
                ),
            ],
          ),
          MedicinePickerField(
            key: ValueKey('picker-$index-${row.medicine?.id ?? 'none'}'),
            medicines: medicines,
            initialMedicine: row.medicine,
            onSelected: (medicine) => setState(() {
              row.medicine = medicine;
              row.gstRate = medicine.gstRate;
              if (row.rateCtrl.text.isEmpty &&
                  medicine.purchasePriceCents != null) {
                row.rateCtrl.text = (medicine.purchasePriceCents! / 100)
                    .toStringAsFixed(2);
              }
            }),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: row.batchCtrl,
                  decoration: const InputDecoration(labelText: 'Batch no.'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: row.qtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Qty'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: row.freeCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Free'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: row.rateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Rate (₹)'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: row.discountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Disc (₹)'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: row.gstRate,
                  decoration: const InputDecoration(labelText: 'GST %'),
                  items: [
                    for (final rate in GstUtils.allowedRates)
                      DropdownMenuItem(value: rate, child: Text('$rate%')),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => row.gstRate = v ?? row.gstRate),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: _saving
                      ? null
                      : () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate:
                                row.manufacturingDate ?? DateTime.now(),
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null && mounted) {
                            setState(() => row.manufacturingDate = picked);
                          }
                        },
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Mfg date'),
                    child: Text(
                      row.manufacturingDate == null
                          ? 'Not set'
                          : dates.DateUtils.display(row.manufacturingDate!),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: _saving
                      ? null
                      : () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: row.expiryDate ?? DateTime.now(),
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null && mounted) {
                            setState(() => row.expiryDate = picked);
                          }
                        },
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Expiry date'),
                    child: Text(
                      row.expiryDate == null
                          ? 'Not set'
                          : dates.DateUtils.display(row.expiryDate!),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
