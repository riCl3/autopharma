import 'package:material_ui/material_ui.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';

/// A single cart line with quantity controls, batch picker entry and
/// line-discount entry (plan SA4). Presentation only.
class CartItemWidget extends StatelessWidget {
  final CartItem item;
  final ValueChanged<int> onQuantityChanged;
  final VoidCallback onRemove;
  final VoidCallback? onBatchTap;
  final VoidCallback? onDiscountTap;

  const CartItemWidget({
    super.key,
    required this.item,
    required this.onQuantityChanged,
    required this.onRemove,
    this.onBatchTap,
    this.onDiscountTap,
  });

  @override
  Widget build(BuildContext context) {
    final batchLabel = item.batchNumber != null
        ? 'Batch ${item.batchNumber}'
        : 'Batch: FEFO';
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                item.medicineName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                item.discountPercent > 0
                    ? '${CurrencyUtils.format(item.unitPriceCents)} each · '
                          '${CurrencyUtils.format(item.lineDiscountCents)} off'
                    : '${CurrencyUtils.format(item.unitPriceCents)} each',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove, size: 20),
                    onPressed: item.quantity > 1
                        ? () => onQuantityChanged(item.quantity - 1)
                        : null,
                  ),
                  Text(
                    '${item.quantity}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add, size: 20),
                    onPressed: () => onQuantityChanged(item.quantity + 1),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: onRemove,
                  ),
                ],
              ),
            ),
            Row(
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.inventory_2_outlined, size: 15),
                  label: Text(batchLabel),
                  onPressed: onBatchTap,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.percent, size: 15),
                  label: Text(
                    item.discountPercent > 0
                        ? 'Disc ${item.discountPercent}%'
                        : 'Add discount',
                  ),
                  onPressed: onDiscountTap,
                ),
                const Spacer(),
                Text(
                  CurrencyUtils.format(item.subtotalCents),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
