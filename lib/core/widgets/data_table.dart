import 'package:material_ui/material_ui.dart';
import 'package:autopharma/core/widgets/empty_state.dart';

/// Minimal, reusable data table with a header row and striped body rows.
///
/// Columns are defined by [headers] and each row builder returns the cells.
class AppDataTable<T> extends StatelessWidget {
  final List<String> headers;
  final List<T> rows;
  final Widget Function(T row, int index) rowBuilder;
  final bool emptyShown;

  const AppDataTable({
    super.key,
    required this.headers,
    required this.rows,
    required this.rowBuilder,
    this.emptyShown = false,
  });

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty && emptyShown) {
      return const EmptyState(
        icon: Icons.inventory_outlined,
        title: 'No records found',
        subtitle: 'Add items to get started.',
      );
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
              ),
            ),
          ),
          child: Row(
            children: headers.map((h) => Expanded(child: Text(h, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)))).toList(),
          ),
        ),
        ...List.generate(rows.length, (i) {
          final isEven = i % 2 == 0;
          return Container(
            color: isEven ? null : Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.1),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
            child: rowBuilder(rows[i], i),
          );
        }),
      ],
    );
  }
}
