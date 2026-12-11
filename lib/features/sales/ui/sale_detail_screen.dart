import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/app_card.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';

/// Sale detail: header + line items with medicine names. Basis for the invoice.
class SaleDetailScreen extends ConsumerStatefulWidget {
  final String saleId;

  const SaleDetailScreen({super.key, required this.saleId});

  @override
  ConsumerState<SaleDetailScreen> createState() => _SaleDetailScreenState();
}

class _SaleDetailScreenState extends ConsumerState<SaleDetailScreen> {
  Sale? _sale;
  List<SaleItem> _items = [];
  Map<String, Medicine> _medMap = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final saleAsync = ref.read(saleNotifierProvider);
    _sale = saleAsync.maybeWhen(
      data: (s) {
        for (final s2 in s.sales) {
          if (s2.id == widget.saleId) return s2;
        }
        return null;
      },
      orElse: () => null,
    );
    final saleRepo = ref.read(saleRepositoryProvider);
    _items = await saleRepo.getItems(widget.saleId);
    final medsAsync = ref.read(medicineNotifierProvider);
    final meds = medsAsync.maybeWhen(
      data: (m) => m,
      orElse: () => <Medicine>[],
    );
    _medMap = {for (final m in meds) m.id: m};
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const AppScaffold(
        title: 'Sale Detail',
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_sale == null) {
      return AppScaffold(
        title: 'Sale Detail',
        body: const Center(child: Text('Sale not found')),
      );
    }

    return AppScaffold(
      title: 'Sale Detail',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Sale ${_sale!.id.substring(0, 8)}',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const Spacer(),
                    Text(
                      saleDate(_sale!.saleDate),
                      style: const TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_sale!.customerId != null)
                  Text('Customer: ${_sale!.customerId}'),
                const SizedBox(height: 12),
                if (_sale!.discountCents > 0) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Subtotal'),
                      Text(CurrencyUtils.format(_sale!.subtotalCents)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Discount'),
                      Text('-${CurrencyUtils.format(_sale!.discountCents)}'),
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Total',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      CurrencyUtils.format(_sale!.totalCents),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text('Items', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (_items.isEmpty)
            const Center(child: Text('No items'))
          else
            ..._items.map((item) {
              final med = _medMap[item.medicineId];
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(
                    med?.name ?? 'Unknown medicine',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'SKU: ${med?.sku ?? '-'}  •  ${CurrencyUtils.format(item.unitPriceCents)} each',
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${item.quantity}x',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        CurrencyUtils.format(item.subtotalCents),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  String saleDate(DateTime d) {
    final now = DateTime.now();
    final diff = now.difference(d).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return '${d.month}/${d.day}/${d.year}';
  }
}
