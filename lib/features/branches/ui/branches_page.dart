import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/status_pill.dart';
import 'package:autopharma/features/branches/data/branch_repository.dart';
import 'package:autopharma/features/branches/domain/branch_notifier.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

/// Multi-branch outlets overview & inter-branch stock transfers (§3 & §14).
class BranchesPage extends ConsumerStatefulWidget {
  const BranchesPage({super.key});

  @override
  ConsumerState<BranchesPage> createState() => _BranchesPageState();
}

class _BranchesPageState extends ConsumerState<BranchesPage> {
  int _tab = 0; // 0 = Branches, 1 = Stock Transfers

  Future<void> _openBranchForm([Branch? existing]) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BranchFormDialog(existing: existing),
    );
  }

  Future<void> _openTransferDialog(List<Branch> branches) async {
    final activeBranches = branches.where((b) => b.isActive).toList();
    if (activeBranches.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Create at least two active branches before transferring stock',
          ),
        ),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TransferStockDialog(branches: activeBranches),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final auth = ref.watch(authNotifierProvider).asData?.value;
    final user = auth?.currentUser;
    final canManageBranches =
        user == null ||
        user.role == EmployeeRole.owner.dbValue ||
        auth!.can(AppPermission.manageSettings);
    final canTransfer =
        user == null || auth!.can(AppPermission.stockAdjust);

    final activeBranchId = ref.watch(activeBranchIdProvider);
    final branchesAsync = ref.watch(branchesNotifierProvider);
    final metricsAsync = ref.watch(branchMetricsProvider);
    final transfersAsync = ref.watch(stockTransfersNotifierProvider);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final title = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Branches & Transfers',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: tokens.textPrimary,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Manage pharmacy outlets, branch stock separation & inter-branch transfers',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            );
            final branches = branchesAsync.asData?.value ?? const <Branch>[];
            final actions = Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (canTransfer)
                  OutlinedButton.icon(
                    onPressed: () => _openTransferDialog(branches),
                    icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                    label: const Text('Transfer stock'),
                  ),
                if (canManageBranches)
                  FilledButton.icon(
                    onPressed: () => _openBranchForm(),
                    icon: const Icon(Icons.add_business_outlined, size: 17),
                    label: const Text('Add branch'),
                  ),
              ],
            );
            if (constraints.maxWidth < 680) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, const SizedBox(height: 12), actions],
              );
            }
            return Row(
              children: [
                Expanded(child: title),
                const SizedBox(width: 12),
                actions,
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _TabPill(
              label: 'Branches',
              selected: _tab == 0,
              onTap: () => setState(() => _tab = 0),
            ),
            _TabPill(
              label: 'Stock Transfers',
              selected: _tab == 1,
              onTap: () => setState(() => _tab = 1),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (_tab == 0)
          metricsAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              ),
            ),
            error: (e, _) => Text('Failed to load branches: $e'),
            data: (metrics) {
              final visible = BranchConstants.canAccessAllBranches(user)
                  ? metrics
                  : metrics
                        .where(
                          (m) =>
                              BranchConstants.canAccessBranch(user, m.branch.id),
                        )
                        .toList();
              return _buildBranchesList(
                visible,
                activeBranchId,
                canManageBranches,
                tokens,
              );
            },
          )
        else
          transfersAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              ),
            ),
            error: (e, _) => Text('Failed to load transfers: $e'),
            data: (transfers) => _buildTransfersList(transfers, tokens),
          ),
      ],
    );
  }

  Widget _buildBranchesList(
    List<BranchMetrics> metrics,
    String activeBranchId,
    bool canManageBranches,
    AppTokens tokens,
  ) {
    return Column(
      children: [
        for (final m in metrics)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: m.branch.id == activeBranchId
                    ? tokens.primary
                    : tokens.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final info = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              m.branch.name,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: tokens.textPrimary,
                              ),
                            ),
                            StatusPill(
                              label: m.branch.code,
                              color: tokens.info,
                            ),
                            if (m.branch.id == activeBranchId)
                              StatusPill(
                                label: 'Active outlet',
                                color: tokens.primary,
                              ),
                            StatusPill(
                              label: m.branch.isActive ? 'Active' : 'Inactive',
                              color: m.branch.isActive
                                  ? tokens.success
                                  : tokens.danger,
                            ),
                          ],
                        ),
                        if (m.branch.address != null ||
                            m.branch.phone != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (m.branch.address != null) m.branch.address!,
                              if (m.branch.phone != null) m.branch.phone!,
                              if (m.branch.gstin != null)
                                'GSTIN: ${m.branch.gstin!}',
                            ].join(' · '),
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    );

                    final actions = Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (m.branch.isActive && m.branch.id != activeBranchId)
                          FilledButton.tonal(
                            onPressed: () {
                              try {
                                ref
                                    .read(activeBranchIdProvider.notifier)
                                    .setBranch(m.branch.id);
                              } on AppException catch (e) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.message)),
                                );
                              }
                            },
                            child: const Text('Switch to branch'),
                          ),
                        if (canManageBranches) ...[
                          OutlinedButton(
                            onPressed: () => _openBranchForm(m.branch),
                            child: const Text('Edit'),
                          ),
                          if (!m.branch.isDefault)
                            OutlinedButton(
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.of(context);
                                try {
                                  await ref
                                      .read(branchesNotifierProvider.notifier)
                                      .setActive(
                                        m.branch.id,
                                        !m.branch.isActive,
                                      );
                                } on AppException catch (e) {
                                  if (!mounted) return;
                                  messenger.showSnackBar(
                                    SnackBar(content: Text(e.message)),
                                  );
                                }
                              },
                              child: Text(
                                m.branch.isActive ? 'Deactivate' : 'Activate',
                              ),
                            ),
                        ],
                      ],
                    );

                    if (constraints.maxWidth < 720) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [info, const SizedBox(height: 12), actions],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: info),
                        const SizedBox(width: 12),
                        actions,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 24,
                  runSpacing: 10,
                  children: [
                    _MiniStat('USABLE STOCK', '${m.usableUnits} units'),
                    _MiniStat(
                      'STOCK VALUE',
                      CurrencyUtils.format(m.stockValueCents),
                    ),
                    _MiniStat('COMPLETED BILLS', '${m.billsCount}'),
                    _MiniStat('TOTAL SALES', CurrencyUtils.format(m.revenueCents)),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildTransfersList(
    List<StockTransferWithDetails> transfers,
    AppTokens tokens,
  ) {
    if (transfers.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tokens.border),
        ),
        child: const Text('No inter-branch stock transfers recorded yet.'),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        children: [
          for (var i = 0; i < transfers.length; i++) ...[
            if (i > 0) Divider(height: 1, color: tokens.border),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        transfers[i].transfer.transferNumber,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(
                        label:
                            '${transfers[i].fromBranchName} → ${transfers[i].toBranchName}',
                        color: tokens.primary,
                      ),
                      const Spacer(),
                      Text(
                        dates.DateUtils.displayTime(
                          transfers[i].transfer.transferDate,
                        ),
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11.5,
                          color: tokens.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    [
                      for (final item in transfers[i].items)
                        '${transfers[i].medicineNames[item.medicineId] ?? item.medicineId} (${item.batchNumber}) × ${item.quantity}',
                    ].join(', '),
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12.5,
                      color: tokens.textSecondary,
                    ),
                  ),
                  if (transfers[i].transfer.employeeName != null ||
                      transfers[i].transfer.notes != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (transfers[i].transfer.employeeName != null)
                          'By ${transfers[i].transfer.employeeName}',
                        if (transfers[i].transfer.notes != null)
                          transfers[i].transfer.notes!,
                      ].join(' · '),
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 11.5,
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: tokens.textMuted,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: tokens.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: selected ? tokens.textPrimary : tokens.surface,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected ? tokens.textPrimary : tokens.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? tokens.surface : tokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _BranchFormDialog extends ConsumerStatefulWidget {
  const _BranchFormDialog({this.existing});

  final Branch? existing;

  @override
  ConsumerState<_BranchFormDialog> createState() => _BranchFormDialogState();
}

class _BranchFormDialogState extends ConsumerState<_BranchFormDialog> {
  final _nameCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _gstinCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final b = widget.existing;
    if (b != null) {
      _nameCtrl.text = b.name;
      _codeCtrl.text = b.code;
      _phoneCtrl.text = b.phone ?? '';
      _addressCtrl.text = b.address ?? '';
      _gstinCtrl.text = b.gstin ?? '';
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _gstinCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final notifier = ref.read(branchesNotifierProvider.notifier);
      if (widget.existing == null) {
        await notifier.createBranch(
          name: _nameCtrl.text,
          code: _codeCtrl.text,
          phone: _phoneCtrl.text,
          address: _addressCtrl.text,
          gstin: _gstinCtrl.text,
        );
      } else {
        await notifier.updateBranch(
          id: widget.existing!.id,
          name: _nameCtrl.text,
          code: _codeCtrl.text,
          phone: _phoneCtrl.text,
          address: _addressCtrl.text,
          gstin: _gstinCtrl.text,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add branch' : 'Edit branch'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Branch name *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _codeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Branch code (e.g. BR2, CITY) *',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phoneCtrl,
                decoration: const InputDecoration(labelText: 'Phone'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _addressCtrl,
                decoration: const InputDecoration(labelText: 'Address'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _gstinCtrl,
                decoration: const InputDecoration(labelText: 'Branch GSTIN'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(color: tokens.danger, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ],
    );
  }
}

class _TransferStockDialog extends ConsumerStatefulWidget {
  const _TransferStockDialog({required this.branches});

  final List<Branch> branches;

  @override
  ConsumerState<_TransferStockDialog> createState() =>
      _TransferStockDialogState();
}

class _TransferStockDialogState extends ConsumerState<_TransferStockDialog> {
  late String _fromBranchId;
  late String _toBranchId;
  String? _selectedBatchId;
  final _qtyCtrl = TextEditingController(text: '1');
  final _notesCtrl = TextEditingController();
  List<InventoryItem> _sourceItems = const [];
  bool _loadingBatches = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fromBranchId = widget.branches.first.id;
    _toBranchId = widget.branches[1].id;
    _loadSourceBatches();
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSourceBatches() async {
    setState(() {
      _loadingBatches = true;
      _selectedBatchId = null;
    });
    final items = await ref
        .read(inventoryRepositoryProvider)
        .getInventoryItems(branchId: _fromBranchId);
    if (!mounted) return;
    setState(() {
      _sourceItems = items;
      _loadingBatches = false;
    });
  }

  Future<void> _submit() async {
    final batchId = _selectedBatchId;
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
    if (batchId == null) {
      setState(() => _error = 'Select a source batch');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(stockTransfersNotifierProvider.notifier).transferStock(
            fromBranchId: _fromBranchId,
            toBranchId: _toBranchId,
            lines: [
              BranchTransferLineInput(sourceBatchId: batchId, quantity: qty),
            ],
            notes: _notesCtrl.text,
          );
      if (!mounted) return;
      Navigator.of(context).pop();
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final availableBatches = <(Medicine, InventoryBatchData)>[
      for (final item in _sourceItems)
        for (final b in item.batches)
          if (usableQuantity(b) > 0) (item.medicine, b),
    ];

    return AlertDialog(
      title: const Text('Transfer stock between branches'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _fromBranchId,
                decoration: const InputDecoration(labelText: 'From branch'),
                items: [
                  for (final b in widget.branches)
                    DropdownMenuItem(value: b.id, child: Text(b.name)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _fromBranchId = v);
                  _loadSourceBatches();
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _toBranchId,
                decoration: const InputDecoration(labelText: 'To branch'),
                items: [
                  for (final b in widget.branches)
                    DropdownMenuItem(value: b.id, child: Text(b.name)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _toBranchId = v);
                },
              ),
              const SizedBox(height: 10),
              if (_loadingBatches)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: _selectedBatchId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Batch to transfer',
                  ),
                  items: [
                    for (final entry in availableBatches)
                      DropdownMenuItem(
                        value: entry.$2.id,
                        child: Text(
                          '${entry.$1.name} · ${entry.$2.batchNumber} (${entry.$2.quantity} avail.)',
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _selectedBatchId = v),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: _qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Quantity'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                decoration: const InputDecoration(labelText: 'Notes (optional)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(color: tokens.danger, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(_saving ? 'Transferring…' : 'Transfer'),
        ),
      ],
    );
  }
}
