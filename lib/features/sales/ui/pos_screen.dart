import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:autopharma/core/constants/app_constants.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/logging/diagnostics.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/qr_scanner_screen.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/inventory/domain/medicine_search.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';
import 'package:autopharma/features/sales/ui/cart_item.dart';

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
    try {
      await notifier.checkout();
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
    return ref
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
  final int subtotalCents;
  final int discountCents;
  final int discountPercent;
  final int totalCents;
  final int itemCount;
  final VoidCallback onCheckout;

  const _CartPanel({
    required this.cart,
    required this.payments,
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
    if (_paidCents + amountCents > widget.totalCents) {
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
    try {
      notifier.setLineDiscount(item.medicineId, percent);
    } on ValidationException {
      final code = await _promptOverrideCode();
      if (!mounted || code == null) return;
      try {
        notifier.setLineDiscount(item.medicineId, percent, overrideCode: code);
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

  Future<String?> _promptOverrideCode() {
    final codeCtrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Manager override'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Discounts above ${AppConstants.maxDiscountPercent}% need a '
              'manager override code.',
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
    try {
      notifier.setDiscountPercent(percent);
    } on ValidationException {
      // Over the limit without override: ask for the manager code.
      final code = await _promptOverrideCode();
      if (!mounted || code == null) return;
      try {
        notifier.setDiscountPercent(percent, overrideCode: code);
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
            if (widget.totalCents - _paidCents > 0)
              _totalRow('Due on credit', widget.totalCents - _paidCents),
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
