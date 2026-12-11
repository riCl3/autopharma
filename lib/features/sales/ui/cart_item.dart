import 'package:flutter/material.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';

/// A single cart line with quantity controls. Presentation only.
class CartItemWidget extends StatelessWidget {
  final CartItem item;
  final ValueChanged<int> onQuantityChanged;
  final VoidCallback onRemove;

  const CartItemWidget({
    super.key,
    required this.item,
    required this.onQuantityChanged,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ListTile(
        title: Text(
          item.medicineName,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text('${CurrencyUtils.format(item.unitPriceCents)} each'),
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
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}
