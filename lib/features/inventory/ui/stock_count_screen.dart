import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/employees/ui/permission_guard.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

/// Physical stock count & reconciliation (plan B4): enter counted
/// quantities per batch (saved to the draft as you type), review variance,
/// then apply — applying writes `physical_correction` adjustments and
/// movements and re-syncs medicine stock totals.
class StockCountScreen extends ConsumerStatefulWidget {
  const StockCountScreen({super.key});

  @override
  ConsumerState<StockCountScreen> createState() => _StockCountScreenState();
}

class _StockCountScreenState extends ConsumerState<StockCountScreen> {
  StockCount? _count;
  List<StockCountLine> _lines = [];
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, int?> _counted = {};
  bool _loading = true;
  bool _applying = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final notifier = ref.read(inventoryNotifierProvider.notifier);
      final count = await notifier.getOrCreateDraftStockCount();
      final lines = await notifier.getStockCountLines(count.id);
      for (final line in lines) {
        _controllers[line.id] = TextEditingController(
          text: line.countedQuantity?.toString() ?? '',
        );
        _counted[line.id] = line.countedQuantity;
      }
      if (!mounted) return;
      setState(() {
        _count = count;
        _lines = lines;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load the stock count: $e';
      });
    }
  }

  Future<void> _onCountedChanged(String lineId, String text) async {
    final value = text.trim().isEmpty ? null : int.tryParse(text.trim());
    setState(() => _counted[lineId] = value);
    try {
      await ref
          .read(inventoryNotifierProvider.notifier)
          .setCountedQuantity(lineId, value);
    } catch (_) {
      // Draft saving is best-effort per keystroke; Apply re-validates.
    }
  }

  int get _varianceLines => _lines.where((l) {
    final counted = _counted[l.id];
    return counted != null && counted != l.systemQuantity;
  }).length;

  int get _totalVariance => _lines.fold<int>(0, (sum, l) {
    final counted = _counted[l.id];
    return counted == null ? sum : sum + (counted - l.systemQuantity).abs();
  });

  Future<void> _apply() async {
    final count = _count;
    if (count == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apply stock count?'),
        content: Text(
          '$_varianceLines batch(es) differ from system quantities '
          '(total variance $_totalVariance units). Applying writes '
          'physical corrections and updates stock. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Apply count'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      final corrected = await ref
          .read(inventoryNotifierProvider.notifier)
          .applyStockCount(count.id);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Stock count applied — $corrected correction(s)'),
        ),
      );
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _error = 'Could not apply the stock count: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    if (_loading) {
      return const AppScaffold(
        title: 'Physical stock count',
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final state = ref.watch(inventoryNotifierProvider).value;
    return PermissionGuard(
      permission: AppPermission.stockAdjust,
      featureName: 'Physical stock count',
      child: _buildScaffold(context, tokens, state),
    );
  }

  Widget _buildScaffold(
    BuildContext context,
    AppTokens tokens,
    InventoryState? state,
  ) {
    final names = {
      for (final item in state?.items ?? const <InventoryItem>[])
        item.medicine.id: item.medicine.name,
    };
    final batchNumbers = {
      for (final item in state?.items ?? const <InventoryItem>[])
        for (final batch in item.batches) batch.id: batch.batchNumber,
    };

    return AppScaffold(
      title: 'Physical stock count',
      body: Column(
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                _error!,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tokens.danger,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Draft counts save as you type. $_varianceLines batch(es) '
              'with variance · total variance $_totalVariance units.',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: tokens.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: _lines.isEmpty
                ? const Center(child: Text('No batches to count.'))
                : ListView.builder(
                    itemCount: _lines.length,
                    itemBuilder: (context, index) {
                      final line = _lines[index];
                      final counted = _counted[line.id];
                      final variance = counted == null
                          ? null
                          : counted - line.systemQuantity;
                      return ListTile(
                        title: Text(
                          '${names[line.medicineId] ?? 'Unknown'} · '
                          '${batchNumbers[line.batchId] ?? line.batchId}',
                        ),
                        subtitle: Text(
                          'System: ${line.systemQuantity}'
                          '${variance == null ? '' : ' · Variance: ${variance > 0 ? '+' : ''}$variance'}',
                          style: TextStyle(
                            color: variance == null || variance == 0
                                ? null
                                : tokens.warning,
                            fontWeight: variance == null || variance == 0
                                ? null
                                : FontWeight.w700,
                          ),
                        ),
                        trailing: SizedBox(
                          width: 110,
                          child: TextField(
                            controller: _controllers[line.id],
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.right,
                            decoration: const InputDecoration(
                              labelText: 'Counted',
                              isDense: true,
                            ),
                            onChanged: (text) =>
                                _onCountedChanged(line.id, text),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: _applying
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.fact_check_outlined, size: 17),
                label: Text(_applying ? 'Applying…' : 'Apply stock count'),
                onPressed: _applying || _lines.isEmpty ? null : _apply,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
