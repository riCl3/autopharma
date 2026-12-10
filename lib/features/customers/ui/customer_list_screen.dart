import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/empty_state.dart';
import 'package:autopharma/features/customers/domain/customer_notifier.dart';

class CustomerListScreen extends ConsumerWidget {
  const CustomerListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customers = ref.watch(customerNotifierProvider);

    return customers.when(
      data: (list) => AppScaffold(
        title: 'Customers',
        floatingActionButton: AppButton(
          text: 'Add Customer',
          icon: Icons.person_add,
          onPressed: () => context.push('/customers/form'),
        ),
        body: list.isEmpty
            ? const EmptyState(
                icon: Icons.people_outline,
                title: 'No customers',
                subtitle: 'Add customers to issue invoices.',
              )
            : ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => ListTile(
                  leading: CircleAvatar(
                    child: Text(list[i].name.isNotEmpty ? list[i].name[0].toUpperCase() : '?'),
                  ),
                  title: Text(list[i].name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: list[i].phone != null && list[i].phone!.isNotEmpty
                      ? Text(list[i].phone!)
                      : null,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/customers/form/${list[i].id}'),
                ),
              ),
      ),
      loading: () => const AppScaffold(
        title: 'Customers',
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => AppScaffold(
        title: 'Customers',
        body: Center(child: Text('Error: $e')),
      ),
    );
  }
}
