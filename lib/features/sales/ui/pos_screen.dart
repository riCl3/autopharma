import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:autopharma/core/constants/app_constants.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/logging/diagnostics.dart';
import 'package:autopharma/core/reporting/export_service.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/qr_scanner_screen.dart';
import 'package:autopharma/features/customers/domain/customer_notifier.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/employees/ui/permission_guard.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/inventory/domain/medicine_search.dart';
import 'package:autopharma/features/prescriptions/domain/prescription_notifier.dart';
import 'package:autopharma/features/prescriptions/ui/prescription_form_dialog.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';
import 'package:autopharma/features/sales/invoice_pdf.dart';
import 'package:autopharma/features/sales/ui/cart_item.dart';
import 'package:autopharma/features/settings/data/settings_repository.dart';
import 'package:autopharma/features/settings/domain/settings_notifier.dart';

/// Point-of-sale screen: fuzzy-search medicines, scan QR/barcodes into
/// the cart, apply a (guarded) billing discount, checkout.
///
/// Responsive: side-by-side on wide screens, stacked on narrow.
/// Both branches give the medicine list and cart panel bounded (tight)
/// heights via flex + stretch, so their internal `Expanded` widgets never
/// see unbounded constraints.
class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key});

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkout() async {
    final notifier = ref.read(saleNotifierProvider.notifier);
    final current = ref.read(saleNotifierProvider).value;
    if (current != null &&
        current.hasRxItems &&
        current.prescriptionId == null) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Prescription required'),
          content: const Text(
            'One or more medicines in the cart require a prescription. '
            'Attach a prescription before completing the sale, or continue '
            'if verified physically.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () async {
                Navigator.of(context).pop(false);
                final created = await showPrescriptionFormDialog(
                  this.context,
                  initialCustomerId: current.customerId,
                  initialPatientName: current.customerName,
                );
                if (created != null && mounted) {
                  notifier.setPrescription(
                    created.id,
                    '${created.rxNumber} · ${created.patientName}',
                  );
                }
              },
              child: const Text('Attach Rx'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Proceed'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }
    try {
      final sale = await notifier.checkout();
      final settings = ref.read(settingsNotifierProvider).value;
      if (settings != null && settings.autoPrintReceipt) {
        try {
          final repo = ref.read(saleRepositoryProvider);
          final items = await repo.getItems(sale.id);
          final payments = await repo.getPayments(sale.id);
          final customer = sale.customerId == null
              ? null
              : await ref
                    .read(customerRepositoryProvider)
                    .getById(sale.customerId!);
          final bytes = await buildInvoicePdf(
            sale: sale,
            items: items,
            payments: payments,
            customerName: customer?.name,
            settings: settings,
            thermalWidthMm: InvoiceFormats.thermalWidthMm(
              settings.invoiceFormat,
            ),
          );
          await const ExportService().printPdf(
            bytes,
            name: sale.invoiceNo ?? 'invoice',
          );
        } catch (_) {
          // Printing failure must not undo a completed sale.
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Sale completed')));
        context.push('/sales');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  /// QR/barcode scan → medicine by barcode → add to cart.
  Future<void> _scan() async {
    final code = await scanBarcodeCode(context, title: 'Scan medicine');
    if (!mounted || code == null) {
      Diagnostics.instance.info(
        'scan.cancelled',
        category: 'scanner',
        data: {'found': false},
      );
      return;
    }
    final medicine = await ref
        .read(medicineRepositoryProvider)
        .getByBarcode(code);
    if (!mounted) return;
    Diagnostics.instance.info(
      'scan.completed',
      category: 'scanner',
      data: {'code': code, 'found': medicine != null},
    );
    final messenger = ScaffoldMessenger.of(context);
    if (medicine == null) {
      messenger.showSnackBar(
        SnackBar(content: Text('No medicine found for code $code')),
      );
      return;
    }
    if (!medicine.isActive) {
      messenger.showSnackBar(
        SnackBar(content: Text('${medicine.name} is inactive')),
      );
      return;
    }
    if (medicine.stock <= 0) {
      messenger.showSnackBar(
        SnackBar(content: Text('${medicine.name} is out of stock')),
      );
      return;
    }
    ref.read(saleNotifierProvider.notifier).addToCart(medicine);
    messenger.showSnackBar(SnackBar(content: Text('Added ${medicine.name}')));
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGuard(
      permission: AppPermission.billing,
      featureName: 'POS Billing',
      child: ref
          .watch(saleNotifierProvider)
          .when(
          data: (sale) => ref
              .watch(medicineNotifierProvider)
              .when(
                data: (allMedicines) {
                  final medicines = MedicineSearch.search(
                    _query,
                    allMedicines.where((m) => m.isActive).toList(),
                  );
                  final searchBar = Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Search name, brand or barcode',
                              prefixIcon: Icon(Icons.search),
                              isDense: true,
                            ),
                            onChanged: (v) => setState(() => _query = v),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          icon: const Icon(Icons.qr_code_scanner),
                          tooltip: 'Scan QR / barcode',
                          onPressed: _scan,
                        ),
                      ],
                    ),
                  );
                  final medicineList = Column(
                    children: [
                      searchBar,
                      Expanded(
                        child: medicines.isEmpty
                            ? Center(
                                child: Text(
                                  _query.isEmpty
                                      ? 'No medicines. Add inventory first.'
                                      : 'No medicines match "$_query".',
                                ),
                              )
                            : ListView.builder(
                                itemCount: medicines.length,
                                itemBuilder: (_, i) {
                                  final m = medicines[i];
                                  final inStock = m.stock > 0;
                                  return ListTile(
                                    title: Text(
                                      m.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${CurrencyUtils.format(m.sellPriceCents)} • Stock ${m.stock}'
                                      '${m.brandName != null ? ' • ${m.brandName}' : ''}',
                                      style: TextStyle(
                                        color: inStock ? null : Colors.red,
                                      ),
                                    ),
                                    trailing: AppButton(
                                      text: inStock ? 'Add' : 'Out',
                                      outlined: true,
                                      onPressed: inStock
                                          ? () => ref
                                                .read(
                                                  saleNotifierProvider.notifier,
                                                )
                                                .addToCart(m)
                                          : null,
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 4,
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  );

                  final cartPanel = _CartPanel(
                    cart: sale.cart,
                    payments: sale.payments,
                    customerId: sale.customerId,
                    customerName: sale.customerName,
                    prescriptionId: sale.prescriptionId,
                    prescriptionLabel: sale.prescriptionLabel,
                    hasRxItems: sale.hasRxItems,
                    exchangeCreditCents: sale.exchangeCreditCents,
                    appliedExchangeCents: sale.appliedExchangeCents,
                    exchangeReturnDocNo: sale.exchangeReturnDocNo,
                    subtotalCents: sale.subtotalCents,
                    discountCents: sale.discountCents,
                    discountPercent: sale.discountPercent,
                    totalCents: sale.totalCents,
                    itemCount: sale.itemCount,
                    onCheckout: _checkout,
                  );

                  return AppScaffold(
                    title: 'Point of Sale',
                    body: LayoutBuilder(
                      builder: (_, constraints) {
                        final wide = constraints.maxWidth > 900;
                        if (wide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(flex: 2, child: medicineList),
                              const SizedBox(width: 12),
                              Expanded(child: cartPanel),
                            ],
                          );
                        }
                        return Column(
                          children: [
                            Expanded(flex: 2, child: medicineList),
                            const SizedBox(height: 12),
                            Expanded(child: cartPanel),
                          ],
                        );
                      },
                    ),
                    floatingActionButton: sale.itemCount > 0
                        ? AppButton(
                            text:
                                'Checkout ${CurrencyUtils.format(sale.totalCents)}',
                            icon: Icons.receipt,
                            onPressed: _checkout,
                          )
                        : null,
                  );
                },
                loading: () => const AppScaffold(
                  title: 'Point of Sale',
                  body: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => AppScaffold(
                  title: 'Point of Sale',
                  body: Center(child: Text('Error: $e')),
                ),
              ),
          loading: () => const AppScaffold(
            title: 'Point of Sale',
            body: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => AppScaffold(
            title: 'Point of Sale',
            body: Center(child: Text('Error: $e')),
          ),
        ),
    );
  }
}

/// Cart panel shown beside (desktop) or below (mobile) the medicine list,
/// with billing discount controls (plan A3/SA5 interim guard).
///
/// Uses a plain [Card] + [Padding] + [Column] (not `AppCard`, which wraps
/// its child in another `Column`): under the tight height given by the
/// parent flex/stretch layout, the inner `Expanded` stays bounded.
class _CartPanel extends ConsumerStatefulWidget {
  final List<CartItem> cart;
  final List<SalePaymentInput> payments;
  final String? customerId;
  final String? customerName;
  final String? prescriptionId;
  final String? prescriptionLabel;
  final bool hasRxItems;
  final int exchangeCreditCents;
  final int appliedExchangeCents;
  final String? exchangeReturnDocNo;
  final int subtotalCents;
  final int discountCents;
  final int discountPercent;
  final int totalCents;
  final int itemCount;
  final VoidCallback onCheckout;

  const _CartPanel({
    required this.cart,
    required this.payments,
    this.customerId,
    this.customerName,
    this.prescriptionId,
    this.prescriptionLabel,
    this.hasRxItems = false,
    this.exchangeCreditCents = 0,
    this.appliedExchangeCents = 0,
    this.exchangeReturnDocNo,
    required this.subtotalCents,
    required this.discountCents,
    required this.discountPercent,
    required this.totalCents,
    required this.itemCount,
    required this.onCheckout,
  });

  @override
  ConsumerState<_CartPanel> createState() => _CartPanelState();
}

class _CartPanelState extends ConsumerState<_CartPanel> {
  final _discountCtrl = TextEditingController();
  final _payCtrl = TextEditingController();
  String _payMode = SalePaymentModes.cash;

  @override
  void dispose() {
    _discountCtrl.dispose();
    _payCtrl.dispose();
    super.dispose();
  }

  int get _paidCents =>
      widget.payments.fold(0, (sum, p) => sum + p.amountCents);

  Future<void> _pickCustomer() async {
    final customers = await ref.read(customerNotifierProvider.future);
    if (!mounted) return;
    final picked = await showDialog<(String?, String?)>(
      context: context,
      builder: (context) => _CustomerPickerDialog(
        customers: customers,
        selectedId: widget.customerId,
        onQuickCreate: (name, phone) async {
          final created = await ref
              .read(customerNotifierProvider.notifier)
              .saveCustomer(id: '', name: name, phone: phone);
          return created;
        },
      ),
    );
    if (picked != null && mounted) {
      ref
          .read(saleNotifierProvider.notifier)
          .setCustomer(picked.$1, picked.$2);
    }
  }

  Future<void> _pickPrescription() async {
    final repo = ref.read(prescriptionRepositoryProvider);
    final saved = widget.customerId != null
        ? await repo.getByCustomerId(widget.customerId!)
        : await repo.getAll();
    if (!mounted) return;
    final selected = await showDialog<Prescription>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Attach prescription'),
        content: SizedBox(
          width: 440,
          child: saved.isEmpty
              ? const Text('No saved prescriptions found. Add a new one below.')
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final rx in saved)
                        ListTile(
                          leading: Icon(
                            rx.verified
                                ? Icons.verified_outlined
                                : Icons.receipt_long_outlined,
                            color: rx.verified ? Colors.green : null,
                          ),
                          title: Text('${rx.rxNumber} · ${rx.patientName}'),
                          subtitle: Text(
                            '${dates.DateUtils.display(rx.rxDate)}'
                            '${rx.doctorName != null ? ' · Dr. ${rx.doctorName}' : ''}',
                          ),
                          onTap: () => Navigator.of(context).pop(rx),
                        ),
                    ],
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.add, size: 17),
            label: const Text('New Rx'),
            onPressed: () async {
              final nav = Navigator.of(context);
              final created = await showPrescriptionFormDialog(
                context,
                initialCustomerId: widget.customerId,
                initialPatientName: widget.customerName,
              );
              if (created != null && nav.mounted) {
                nav.pop(created);
              }
            },
          ),
        ],
      ),
    );
    if (selected != null && mounted) {
      ref
          .read(saleNotifierProvider.notifier)
          .setPrescription(
            selected.id,
            '${selected.rxNumber} · ${selected.patientName}',
          );
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _addPayment() {
    final rupees = double.tryParse(_payCtrl.text.trim());
    final amountCents = rupees == null ? 0 : (rupees * 100).round();
    if (amountCents <= 0) {
      _showSnack('Enter a payment amount greater than zero');
      return;
    }
    if (_paidCents + widget.appliedExchangeCents + amountCents >
        widget.totalCents) {
      _showSnack('Payments cannot exceed the bill total');
      return;
    }
    ref
        .read(saleNotifierProvider.notifier)
        .addPayment(SalePaymentInput(mode: _payMode, amountCents: amountCents));
    _payCtrl.clear();
  }

  Future<void> _showBatchPicker(CartItem item) async {
    final state = ref.read(inventoryNotifierProvider).value;
    final invItem = state?.items
        .where((i) => i.medicine.id == item.medicineId)
        .firstOrNull;
    final batches = invItem?.batches ?? const [];
    if (!mounted) return;
    final picked = await showDialog<String?>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Batch for ${item.medicineName}'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.auto_awesome_outlined),
                title: const Text('FEFO (soonest expiry first)'),
                subtitle: const Text('Auto-selected at checkout'),
                selected: item.batchId == null,
                onTap: () => Navigator.of(context).pop(null),
              ),
              for (final batch in batches)
                ListTile(
                  title: Text('Batch ${batch.batchNumber}'),
                  subtitle: Text(
                    '${batch.quantity} available · '
                    '${batch.expiryDate == null ? 'No expiry' : 'Expiry ${dates.DateUtils.display(batch.expiryDate!)}'}'
                    '${isBatchExpired(batch.expiryDate) ? ' · EXPIRED' : ''}',
                  ),
                  trailing: batch.id == item.batchId
                      ? const Icon(Icons.check, color: Colors.green)
                      : null,
                  enabled: !isBatchExpired(batch.expiryDate),
                  onTap: () => Navigator.of(context).pop(batch.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    final newBatch = picked;
    final batch = batches.where((b) => b.id == newBatch).firstOrNull;
    ref
        .read(saleNotifierProvider.notifier)
        .setBatch(item.medicineId, newBatch, batch?.batchNumber);
  }

  Future<void> _showLineDiscount(CartItem item) async {
    final ctrl = TextEditingController(text: '${item.discountPercent}');
    final percent = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Line discount — ${item.medicineName}'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Discount %'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.of(context).pop(int.tryParse(ctrl.text.trim())),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (!mounted || percent == null) return;
    final notifier = ref.read(saleNotifierProvider.notifier);
    final authState = ref.read(authNotifierProvider).asData?.value;
    final canDiscount = authState?.can(AppPermission.discount) ?? true;
    try {
      if (percent > 0 && !canDiscount) {
        final ok = await _verifyManagerDiscountOverride();
        if (!mounted || !ok) return;
        notifier.setLineDiscount(
          item.medicineId,
          percent,
          verifiedOverride: true,
        );
      } else {
        notifier.setLineDiscount(item.medicineId, percent);
      }
    } on ValidationException {
      final ok = await _verifyManagerDiscountOverride();
      if (!mounted || !ok) return;
      try {
        notifier.setLineDiscount(
          item.medicineId,
          percent,
          verifiedOverride: true,
        );
      } on ValidationException catch (e) {
        if (!mounted) return;
        _showSnack(e.message);
      }
    }
  }

  Future<void> _holdBill() async {
    try {
      await ref.read(saleNotifierProvider.notifier).holdCurrentBill();
      if (!mounted) return;
      _showSnack('Bill held');
    } on ValidationException catch (e) {
      _showSnack(e.message);
    }
  }

  Future<void> _showHeldBills() async {
    final notifier = ref.read(saleNotifierProvider.notifier);
    final bills = await notifier.getHeldBills();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Held bills'),
        content: SizedBox(
          width: 420,
          child: bills.isEmpty
              ? const Text('No held bills.')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final bill in bills)
                      ListTile(
                        title: Text(
                          bill.label ??
                              'Bill ${dates.DateUtils.display(bill.createdAt)}',
                        ),
                        subtitle: Text(
                          '${dates.DateUtils.displayTime(bill.createdAt)}'
                          '${bill.discountPercent > 0 ? ' · ${bill.discountPercent}% disc.' : ''}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              child: const Text('Resume'),
                              onPressed: () async {
                                await notifier.resumeHeldBill(bill);
                                if (context.mounted) {
                                  Navigator.of(context).pop();
                                }
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () async {
                                await notifier.deleteHeldBill(bill.id);
                                if (context.mounted) {
                                  Navigator.of(context).pop();
                                  _showHeldBills();
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<bool> _verifyManagerDiscountOverride() async {
    final code = await _promptOverrideCode();
    if (!mounted || code == null || code.isEmpty) return false;
    final matched = await ref
        .read(employeeRepositoryProvider)
        .verifyManagerOverride(code);
    if (matched != null) return true;
    // Also honor legacy Settings override code if DB wasn't hydrated yet.
    final fallback =
        ref.read(settingsNotifierProvider).value?.managerOverrideCode ??
        AppConstants.managerOverrideCode;
    if (code == fallback) return true;
    if (!mounted) return false;
    _showSnack('Invalid manager PIN or override code');
    return false;
  }

  Future<String?> _promptOverrideCode() {
    final codeCtrl = TextEditingController();
    final maxPct =
        ref.read(settingsNotifierProvider).value?.maxDiscountPercent ??
        AppConstants.maxDiscountPercent;
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Manager override'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Discounts above $maxPct% need a manager override code.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: codeCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Override code'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(codeCtrl.text.trim()),
            child: const Text('Apply with override'),
          ),
        ],
      ),
    );
  }

  Future<void> _applyDiscount() async {
    final percent = int.tryParse(_discountCtrl.text.trim());
    if (percent == null || percent < 0 || percent > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a discount between 0 and 100%')),
      );
      return;
    }
    final notifier = ref.read(saleNotifierProvider.notifier);
    final authState = ref.read(authNotifierProvider).asData?.value;
    final canDiscount = authState?.can(AppPermission.discount) ?? true;
    try {
      if (percent > 0 && !canDiscount) {
        final ok = await _verifyManagerDiscountOverride();
        if (!mounted || !ok) return;
        notifier.setDiscountPercent(percent, verifiedOverride: true);
      } else {
        notifier.setDiscountPercent(percent);
      }
    } on ValidationException {
      // Over the limit without override: ask for manager PIN or override code.
      final ok = await _verifyManagerDiscountOverride();
      if (!mounted || !ok) return;
      try {
        notifier.setDiscountPercent(percent, verifiedOverride: true);
      } on ValidationException catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = widget.cart;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Text(
              'Cart (${widget.itemCount})',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            InkWell(
              onTap: _pickCustomer,
              borderRadius: BorderRadius.circular(8),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Customer',
                  isDense: true,
                  prefixIcon: const Icon(Icons.person_outline, size: 18),
                  suffixIcon: widget.customerId != null
                      ? IconButton(
                          tooltip: 'Clear customer',
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: () => ref
                              .read(saleNotifierProvider.notifier)
                              .setCustomer(null, null),
                        )
                      : const Icon(Icons.arrow_drop_down, size: 20),
                ),
                child: Text(
                  widget.customerName ?? 'Walk-in customer',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (widget.hasRxItems || widget.prescriptionId != null) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: (widget.prescriptionId != null
                          ? Colors.green
                          : Colors.orange)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      widget.prescriptionId != null
                          ? Icons.verified_outlined
                          : Icons.medical_information_outlined,
                      size: 16,
                      color: widget.prescriptionId != null
                          ? Colors.green
                          : Colors.orange.shade800,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        widget.prescriptionId != null
                            ? 'Rx: ${widget.prescriptionLabel}'
                            : 'Rx required for item(s) in cart',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _pickPrescription,
                      child: Text(
                        widget.prescriptionId == null ? 'Attach Rx' : 'Change',
                      ),
                    ),
                    if (widget.prescriptionId != null)
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: const Icon(Icons.close, size: 15),
                        onPressed: () => ref
                            .read(saleNotifierProvider.notifier)
                            .setPrescription(null, null),
                      ),
                  ],
                ),
              ),
            ],
            if (widget.exchangeCreditCents > 0) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.swap_horiz, size: 16, color: Colors.green),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Exchange credit (${widget.exchangeReturnDocNo ?? ''}): '
                        '${CurrencyUtils.format(widget.exchangeCreditCents)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => ref
                          .read(saleNotifierProvider.notifier)
                          .clearExchange(),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            if (cart.isEmpty)
              const Expanded(child: Center(child: Text('Empty cart')))
            else
              Expanded(
                child: ListView.builder(
                  itemCount: cart.length,
                  itemBuilder: (_, i) {
                    final item = cart[i];
                    return CartItemWidget(
                      item: item,
                      onQuantityChanged: (qty) => ref
                          .read(saleNotifierProvider.notifier)
                          .setQuantity(item.medicineId, qty),
                      onRemove: () => ref
                          .read(saleNotifierProvider.notifier)
                          .removeFromCart(item.medicineId),
                      onBatchTap: () => _showBatchPicker(item),
                      onDiscountTap: () => _showLineDiscount(item),
                    );
                  },
                ),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _discountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Discount %',
                      hintText: widget.discountPercent == 0
                          ? '0'
                          : '${widget.discountPercent}%',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _applyDiscount(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: cart.isEmpty ? null : _applyDiscount,
                  child: const Text('Apply'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _totalRow('Subtotal', widget.subtotalCents),
            if (widget.discountCents > 0)
              _totalRow(
                'Discount (${widget.discountPercent}%)',
                -widget.discountCents,
                color: Colors.green,
              ),
            _totalRow('Total', widget.totalCents, bold: true),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _payMode,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Pay mode',
                      isDense: true,
                    ),
                    items: [
                      for (final mode in SalePaymentModes.all)
                        DropdownMenuItem(
                          value: mode,
                          child: Text(SalePaymentModes.label(mode)),
                        ),
                    ],
                    onChanged: cart.isEmpty
                        ? null
                        : (v) => setState(() => _payMode = v ?? _payMode),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _payCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Amount (₹)',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _addPayment(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: cart.isEmpty ? null : _addPayment,
                  child: const Text('Add'),
                ),
              ],
            ),
            for (var i = 0; i < widget.payments.length; i++)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${SalePaymentModes.label(widget.payments[i].mode)} · '
                      '${CurrencyUtils.format(widget.payments[i].amountCents)}',
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () => ref
                        .read(saleNotifierProvider.notifier)
                        .removePaymentAt(i),
                  ),
                ],
              ),
            _totalRow('Paid', _paidCents),
            if (widget.appliedExchangeCents > 0)
              _totalRow(
                'Exchange credit applied',
                widget.appliedExchangeCents,
                color: Colors.green,
              ),
            if (widget.totalCents - _paidCents - widget.appliedExchangeCents > 0)
              _totalRow(
                'Due on credit',
                widget.totalCents - _paidCents - widget.appliedExchangeCents,
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.pause_circle_outline, size: 16),
                    label: const Text('Hold bill'),
                    onPressed: cart.isEmpty ? null : _holdBill,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.play_circle_outline, size: 16),
                    label: const Text('Held bills'),
                    onPressed: _showHeldBills,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            AppButton(
              text: 'Checkout',
              icon: Icons.receipt,
              onPressed: cart.isEmpty ? null : widget.onCheckout,
            ),
          ],
        ),
      ),
    );
  }

  Widget _totalRow(String label, int cents, {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: bold ? FontWeight.bold : FontWeight.w500,
            ),
          ),
          Text(
            CurrencyUtils.format(cents),
            style: TextStyle(
              fontWeight: bold ? FontWeight.bold : FontWeight.w500,
              fontSize: bold ? 18 : 14,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerPickerDialog extends StatefulWidget {
  const _CustomerPickerDialog({
    required this.customers,
    required this.selectedId,
    required this.onQuickCreate,
  });

  final List<Customer> customers;
  final String? selectedId;
  final Future<Customer> Function(String name, String? phone) onQuickCreate;

  @override
  State<_CustomerPickerDialog> createState() => _CustomerPickerDialogState();
}

class _CustomerPickerDialogState extends State<_CustomerPickerDialog> {
  String _query = '';
  bool _creating = false;
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.customers.where((c) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return c.name.toLowerCase().contains(q) ||
          (c.phone?.toLowerCase().contains(q) ?? false);
    }).toList();

    return AlertDialog(
      title: Text(_creating ? 'New customer' : 'Select customer'),
      content: SizedBox(
        width: 420,
        child: _creating
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(labelText: 'Name *'),
                    autofocus: true,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _phoneCtrl,
                    decoration: const InputDecoration(labelText: 'Phone'),
                    keyboardType: TextInputType.phone,
                  ),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Search name or phone',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _query = v.trim()),
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        ListTile(
                          leading: const Icon(Icons.person_off_outlined),
                          title: const Text('Walk-in customer'),
                          selected: widget.selectedId == null,
                          onTap: () => Navigator.of(context).pop((null, null)),
                        ),
                        for (final c in filtered)
                          ListTile(
                            leading: const Icon(Icons.person_outline),
                            title: Text(c.name),
                            subtitle: c.phone != null ? Text(c.phone!) : null,
                            selected: c.id == widget.selectedId,
                            onTap: () =>
                                Navigator.of(context).pop((c.id, c.name)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        if (!_creating)
          TextButton.icon(
            icon: const Icon(Icons.person_add_outlined, size: 17),
            label: const Text('Quick add'),
            onPressed: () => setState(() => _creating = true),
          )
        else
          TextButton(
            onPressed: () => setState(() => _creating = false),
            child: const Text('Back'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (_creating)
          ElevatedButton(
            onPressed: () async {
              final name = _nameCtrl.text.trim();
              if (name.isEmpty) return;
              final nav = Navigator.of(context);
              final created = await widget.onQuickCreate(
                name,
                _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
              );
              nav.pop((created.id, created.name));
            },
            child: const Text('Save & select'),
          ),
      ],
    );
  }
}
