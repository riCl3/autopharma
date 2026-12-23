import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_scaffold.dart';
import 'package:autopharma/core/widgets/empty_state.dart';
import 'package:autopharma/core/widgets/status_pill.dart';
import 'package:autopharma/features/customers/domain/customer_notifier.dart';
import 'package:autopharma/features/prescriptions/domain/prescription_notifier.dart';
import 'package:autopharma/features/prescriptions/ui/prescription_detail_dialog.dart';
import 'package:autopharma/features/prescriptions/ui/prescription_form_dialog.dart';

enum _RxFilter { all, pendingVerification, verified, linkedToSale }

/// Prescription records hub (§8): search by customer/patient/doctor/Rx#,
/// filter by verification status, upload & verify prescriptions, view bills.
class PrescriptionsPage extends ConsumerStatefulWidget {
  const PrescriptionsPage({super.key});

  @override
  ConsumerState<PrescriptionsPage> createState() => _PrescriptionsPageState();
}

class _PrescriptionsPageState extends ConsumerState<PrescriptionsPage> {
  String _query = '';
  _RxFilter _filter = _RxFilter.all;

  bool _matches(Prescription rx, Map<String, Customer> customerById) {
    final cust = rx.customerId == null ? null : customerById[rx.customerId!];
    final q = _query.toLowerCase();
    final matchesQuery =
        q.isEmpty ||
        rx.rxNumber.toLowerCase().contains(q) ||
        rx.patientName.toLowerCase().contains(q) ||
        (rx.doctorName?.toLowerCase().contains(q) ?? false) ||
        (cust?.name.toLowerCase().contains(q) ?? false) ||
        (cust?.phone?.toLowerCase().contains(q) ?? false);
    if (!matchesQuery) return false;
    return switch (_filter) {
      _RxFilter.all => true,
      _RxFilter.pendingVerification => !rx.verified,
      _RxFilter.verified => rx.verified,
      _RxFilter.linkedToSale => rx.saleId != null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final asyncRx = ref.watch(prescriptionNotifierProvider);
    final customers =
        ref.watch(customerNotifierProvider).value ?? const <Customer>[];
    final customerById = {for (final c in customers) c.id: c};

    return asyncRx.when(
      loading: () => const AppScaffold(
        title: 'Prescriptions',
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => AppScaffold(
        title: 'Prescriptions',
        body: Center(child: Text('Error: $e')),
      ),
      data: (list) {
        final visible = list
            .where((rx) => _matches(rx, customerById))
            .toList(growable: false);
        return AppScaffold(
          title: 'Prescriptions',
          floatingActionButton: AppButton(
            text: 'New Prescription',
            icon: Icons.add,
            onPressed: () => showPrescriptionFormDialog(context),
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    labelText:
                        'Search by customer, patient, doctor or Rx number',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final f in _RxFilter.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(switch (f) {
                            _RxFilter.all => 'All (${list.length})',
                            _RxFilter.pendingVerification =>
                              'Pending verification',
                            _RxFilter.verified => 'Verified',
                            _RxFilter.linkedToSale => 'Linked to bill',
                          }),
                          selected: _filter == f,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: visible.isEmpty
                    ? const EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'No prescriptions found',
                        subtitle:
                            'Record a prescription here or attach one during POS billing.',
                      )
                    : ListView.builder(
                        itemCount: visible.length,
                        itemBuilder: (context, i) {
                          final rx = visible[i];
                          final cust = rx.customerId == null
                              ? null
                              : customerById[rx.customerId!];
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  (rx.verified ? tokens.success : tokens.warning)
                                      .withValues(alpha: 0.14),
                              child: Icon(
                                rx.verified
                                    ? Icons.verified_outlined
                                    : Icons.pending_actions_outlined,
                                color: rx.verified
                                    ? tokens.success
                                    : tokens.warning,
                              ),
                            ),
                            title: Text(
                              '${rx.rxNumber} · ${rx.patientName}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              [
                                dates.DateUtils.display(rx.rxDate),
                                if (cust != null) 'Customer: ${cust.name}',
                                if (rx.doctorName != null)
                                  'Dr. ${rx.doctorName}',
                                if (rx.attachmentPath != null) 'File attached',
                              ].join(' · '),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                StatusPill(
                                  label: rx.verified ? 'Verified' : 'Unverified',
                                  color: rx.verified
                                      ? tokens.success
                                      : tokens.warning,
                                ),
                                if (rx.saleId != null) ...[
                                  const SizedBox(width: 6),
                                  IconButton(
                                    tooltip: 'View linked bill',
                                    icon: const Icon(
                                      Icons.receipt_outlined,
                                      size: 19,
                                    ),
                                    onPressed: () => context.push(
                                      '/sales/detail/${rx.saleId}',
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            onTap: () => showPrescriptionDetailDialog(
                              context,
                              prescription: rx,
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
