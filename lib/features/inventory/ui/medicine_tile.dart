import 'package:flutter/material.dart';
import 'package:autopharma/core/database/app_database.dart';

/// Read-only row for a medicine. Emits events; contains no business logic.
class MedicineTile extends StatelessWidget {
  final Medicine medicine;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const MedicineTile({
    super.key,
    required this.medicine,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isLow = medicine.stock <= medicine.lowStockThreshold;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        child: Text(medicine.name.isNotEmpty ? medicine.name[0].toUpperCase() : '?',
            style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      title: Text(
        medicine.name,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (medicine.sku != null && medicine.sku!.isNotEmpty)
            Text('SKU: ${medicine.sku}'),
          Text(
            '\$${(medicine.priceCents / 100).toStringAsFixed(2)}  •  Stock: ${medicine.stock}',
          ),
        ],
      ),
      trailing: isLow
          ? const Text('LOW', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 11))
          : const Text('OK', style: TextStyle(color: Colors.green, fontSize: 11)),
      onTap: onEdit,
    );
  }
}
