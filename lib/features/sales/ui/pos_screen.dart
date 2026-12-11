import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';
import 'package:autopharma/features/sales/ui/cart_item.dart';

/// Point-of-sale screen: browse medicines, build a cart, checkout.
///
/// Responsive: side-by-side on wide screens, stacked on narrow.
/// Both branches give the medicine list and cart panel bounded (tight)
/// heights via flex + stretch, so their internal `Expanded` widgets never
/// see unbounded constraints.
class PosScreen extends ConsumerWidget {
  const PosScreen({super.key});

  Future<void> _checkout(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(saleNotifierProvider.notifier);
    try {
      await notifier.checkout();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Sale completed')));
        context.push('/sales');
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(saleNotifierProvider)
        .when(
          data: (sale) => ref
              .watch(medicineNotifierProvider)
              .when(
                data: (medicines) {
                  final medicineList = medicines.isEmpty
                      ? const Center(
                          child: Text('No medicines. Add inventory first.'),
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
                                '${CurrencyUtils.format(m.sellPriceCents)} • Stock ${m.stock}',
                                style: TextStyle(
                                  color: inStock ? null : Colors.red,
                                ),
                              ),
                              trailing: AppButton(
                                text: inStock ? 'Add' : 'Out',
                                outlined: true,
                                onPressed: inStock
                                    ? () => ref
                                          .read(saleNotifierProvider.notifier)
                                          .addToCart(m)
                                    : null,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                            );
                          },
                        );

                  final cartPanel = _CartPanel(
                    cart: sale.cart,
                    totalCents: sale.totalCents,
                    itemCount: sale.itemCount,
                    onCheckout: () => _checkout(context, ref),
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
                            onPressed: () => _checkout(context, ref),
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

/// Cart panel shown beside (desktop) or below (mobile) the medicine list.
///
/// Uses a plain [Card] + [Padding] + [Column] (not `AppCard`, which wraps
/// its child in another `Column`): under the tight height given by the
/// parent flex/stretch layout, the inner `Expanded` stays bounded.
class _CartPanel extends ConsumerWidget {
  final List<CartItem> cart;
  final int totalCents;
  final int itemCount;
  final VoidCallback onCheckout;

  const _CartPanel({
    required this.cart,
    required this.totalCents,
    required this.itemCount,
    required this.onCheckout,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Text(
              'Cart ($itemCount)',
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
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  CurrencyUtils.format(totalCents),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            AppButton(
              text: 'Checkout',
              icon: Icons.receipt,
              onPressed: cart.isEmpty ? null : onCheckout,
            ),
          ],
        ),
      ),
    );
  }
}
