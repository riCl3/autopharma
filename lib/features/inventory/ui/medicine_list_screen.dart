import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/empty_state.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';
import 'package:autopharma/features/inventory/ui/medicine_tile.dart';

/// Inventory list screen. Reads provider state, delegates actions to notifier.
class MedicineListScreen extends ConsumerWidget {
  const MedicineListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final medicines = ref.watch(medicineNotifierProvider);

    return medicines.when(
      data: (list) => AppScaffold(
        title: 'Inventory',
        floatingActionButton: AppButton(
          text: 'Add Medicine',
          icon: Icons.add,
          onPressed: () => context.push('/inventory/form'),
        ),
        body: list.isEmpty
            ? const EmptyState(
                icon: Icons.medication_outlined,
                title: 'No medicines',
                subtitle: 'Add your first medicine to track inventory.',
              )
            : ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => MedicineTile(
                  medicine: list[i],
                  onEdit: () => context.push('/inventory/form/${list[i].id}'),
                  onDelete: () => _confirmDelete(context, ref, list[i].id),
                ),
              ),
      ),
      loading: () => const AppScaffold(
        title: 'Inventory',
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => AppScaffold(
        title: 'Inventory',
        body: Center(child: Text('Error loading inventory: $e')),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref, String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete medicine?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await ref.read(medicineNotifierProvider.notifier).deleteMedicine(id);
    }
  }
}
