import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:autopharma/core/constants/app_constants.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/qr_scanner_screen.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/inventory/domain/medicine_search.dart';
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
    if (!mounted || code == null) return;
    final medicine = await ref
        .read(medicineRepositoryProvider)
        .getByBarcode(code);
    if (!mounted) return;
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
  final int subtotalCents;
  final int discountCents;
  final int discountPercent;
  final int totalCents;
  final int itemCount;
  final VoidCallback onCheckout;

  const _CartPanel({
    required this.cart,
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

  @override
  void dispose() {
    _discountCtrl.dispose();
    super.dispose();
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
