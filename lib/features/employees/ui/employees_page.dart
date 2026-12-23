import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/status_pill.dart';
import 'package:autopharma/features/branches/domain/branch_notifier.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/employees/domain/employee_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/employees/ui/permission_guard.dart';

/// Team accounts, roles, granular permissions, and accountability activity log (§11).
class EmployeesPage extends ConsumerStatefulWidget {
  const EmployeesPage({super.key});

  @override
  ConsumerState<EmployeesPage> createState() => _EmployeesPageState();
}

class _EmployeesPageState extends ConsumerState<EmployeesPage> {
  int _tab = 0; // 0 = Employees, 1 = Activity Log
  String? _filterEmployeeId;
  String? _filterEntityType;

  Future<void> _openEmployeeForm([Employee? existing]) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EmployeeFormDialog(existing: existing),
    );
  }

  Future<void> _toggleActive(Employee emp) async {
    try {
      await ref
          .read(employeeListNotifierProvider.notifier)
          .setActive(emp.id, !emp.isActive);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            emp.isActive
                ? 'Deactivated ${emp.name}'
                : 'Reactivated ${emp.name}',
          ),
        ),
      );
    } on AppException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final staffAsync = ref.watch(employeeListNotifierProvider);
    final logsAsync = ref.watch(activityLogNotifierProvider);

    return PermissionGuard(
      permission: AppPermission.manageUsers,
      featureName: 'Team & Access Management',
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final title = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Team & Access',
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
                    'Employee accounts, role permissions and accountability audit trail',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              );
              final addBtn = FilledButton.icon(
                onPressed: () => _openEmployeeForm(),
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 17),
                label: const Text('Add employee'),
              );
              if (constraints.maxWidth < 560) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, const SizedBox(height: 12), addBtn],
                );
              }
              return Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 12),
                  addBtn,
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
                label: 'Employees',
                selected: _tab == 0,
                onTap: () => setState(() => _tab = 0),
              ),
              _TabPill(
                label: 'Activity Log',
                selected: _tab == 1,
                onTap: () => setState(() => _tab = 1),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (_tab == 0)
            staffAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (err, _) => Text('Failed to load staff: $err'),
              data: (employees) => _buildEmployeesList(employees, tokens),
            )
          else
            _buildActivityLogView(
              logsAsync,
              staffAsync.asData?.value ?? const [],
              tokens,
            ),
        ],
      ),
    );
  }

  Widget _buildEmployeesList(List<Employee> employees, AppTokens tokens) {
    if (employees.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tokens.border),
        ),
        child: const Text('No employees configured yet.'),
      );
    }

    return Column(
      children: [
        for (final emp in employees)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tokens.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final role = EmployeeRole.fromDb(emp.role);
                    final identity = Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: emp.isActive
                              ? tokens.primary.withValues(alpha: 0.12)
                              : tokens.surfaceAlt,
                          child: Text(
                            emp.name.isEmpty
                                ? '?'
                                : emp.name[0].toUpperCase(),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: emp.isActive
                                  ? tokens.primary
                                  : tokens.textMuted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      emp.name,
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  StatusPill(
                                    label: role.label,
                                    color: role == EmployeeRole.owner
                                        ? tokens.info
                                        : tokens.textMuted,
                                  ),
                                  const SizedBox(width: 6),
                                  StatusPill(
                                    label: emp.isActive ? 'Active' : 'Inactive',
                                    color: emp.isActive
                                        ? tokens.success
                                        : tokens.danger,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '@${emp.username}'
                                '${emp.phone != null ? ' · ${emp.phone}' : ''}'
                                '${emp.lastLoginAt != null ? ' · Last login ${dates.DateUtils.displayTime(emp.lastLoginAt!)}' : ''}',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );

                    final actions = Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () => _openEmployeeForm(emp),
                          child: const Text('Edit'),
                        ),
                        OutlinedButton(
                          onPressed: () => _toggleActive(emp),
                          child: Text(
                            emp.isActive ? 'Deactivate' : 'Activate',
                          ),
                        ),
                      ],
                    );

                    if (constraints.maxWidth < 680) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [identity, const SizedBox(height: 10), actions],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: identity),
                        const SizedBox(width: 12),
                        actions,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final perm in AppPermission.values)
                      if (perm.isGranted(emp))
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.surfaceAlt,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            perm.label,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildActivityLogView(
    AsyncValue<List<ActivityLog>> logsAsync,
    List<Employee> employees,
    AppTokens tokens,
  ) {
    const categories = <String, String>{
      '': 'All',
      'sale': 'Sales',
      'purchase': 'Purchases',
      'inventory': 'Inventory',
      'employee': 'Team',
      'auth': 'Login / Lock',
      'settings': 'Settings',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.border),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String?>(
                  initialValue: _filterEmployeeId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Employee',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All employees'),
                    ),
                    for (final e in employees)
                      DropdownMenuItem<String?>(
                        value: e.id,
                        child: Text(e.name),
                      ),
                  ],
                  onChanged: (val) {
                    setState(() => _filterEmployeeId = val);
                    ref
                        .read(activityLogNotifierProvider.notifier)
                        .applyFilter(
                          employeeId: _filterEmployeeId,
                          entityType: _filterEntityType,
                        );
                  },
                ),
              ),
              for (final entry in categories.entries)
                _TabPill(
                  label: entry.value,
                  selected: (_filterEntityType ?? '') == entry.key,
                  onTap: () {
                    final next = entry.key.isEmpty ? null : entry.key;
                    setState(() => _filterEntityType = next);
                    ref
                        .read(activityLogNotifierProvider.notifier)
                        .applyFilter(
                          employeeId: _filterEmployeeId,
                          entityType: next,
                        );
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        logsAsync.when(
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (err, _) => Text('Failed to load activity log: $err'),
          data: (logs) {
            if (logs.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tokens.border),
                ),
                child: const Text('No activity recorded yet.'),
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
                  for (var i = 0; i < logs.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: tokens.border),
                    _ActivityRow(log: logs[i]),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.log});

  final ActivityLog log;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final roleLabel = log.employeeRole == null
        ? ''
        : ' (${EmployeeRole.fromDb(log.employeeRole!).label})';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: tokens.surfaceAlt,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              log.action,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: tokens.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  log.summary,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${log.employeeName}$roleLabel'
                  '${log.details != null && log.details!.isNotEmpty ? ' · ${log.details}' : ''}',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            dates.DateUtils.displayTime(log.createdAt),
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 11.5,
              color: tokens.textMuted,
            ),
          ),
        ],
      ),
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

class _EmployeeFormDialog extends ConsumerStatefulWidget {
  const _EmployeeFormDialog({this.existing});

  final Employee? existing;

  @override
  ConsumerState<_EmployeeFormDialog> createState() =>
      _EmployeeFormDialogState();
}

class _EmployeeFormDialogState extends ConsumerState<_EmployeeFormDialog> {
  final _nameCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();

  late EmployeeRole _role;
  late bool _canBill;
  late bool _canDiscount;
  late bool _canReturn;
  late bool _canPurchase;
  late bool _canAdjustStock;
  late bool _canViewReports;
  late bool _canManageUsers;
  late bool _canManageSettings;
  bool _allBranchesAccess = true;
  String? _assignedBranchId;

  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _nameCtrl.text = e.name;
      _userCtrl.text = e.username;
      _phoneCtrl.text = e.phone ?? '';
      _emailCtrl.text = e.email ?? '';
      _role = EmployeeRole.fromDb(e.role);
      _applyPreset(PermissionPreset.fromEmployee(e));
      _allBranchesAccess = BranchConstants.canAccessAllBranches(e);
      _assignedBranchId = e.assignedBranchId ?? BranchConstants.mainBranchId;
    } else {
      _role = EmployeeRole.cashier;
      _applyPreset(_role.defaultPermissions);
      _allBranchesAccess = false;
      _assignedBranchId = BranchConstants.mainBranchId;
    }
  }

  void _applyPreset(PermissionPreset p) {
    _canBill = p.canBill;
    _canDiscount = p.canDiscount;
    _canReturn = p.canReturn;
    _canPurchase = p.canPurchase;
    _canAdjustStock = p.canAdjustStock;
    _canViewReports = p.canViewReports;
    _canManageUsers = p.canManageUsers;
    _canManageSettings = p.canManageSettings;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _userCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final perms = PermissionPreset(
      canBill: _canBill,
      canDiscount: _canDiscount,
      canReturn: _canReturn,
      canPurchase: _canPurchase,
      canAdjustStock: _canAdjustStock,
      canViewReports: _canViewReports,
      canManageUsers: _canManageUsers,
      canManageSettings: _canManageSettings,
    );
    try {
      final notifier = ref.read(employeeListNotifierProvider.notifier);
      if (widget.existing == null) {
        await notifier.createEmployee(
          name: _nameCtrl.text,
          username: _userCtrl.text,
          phone: _phoneCtrl.text,
          email: _emailCtrl.text,
          role: _role,
          pin: _pinCtrl.text,
          permissions: perms,
          assignedBranchId: _allBranchesAccess ? null : _assignedBranchId,
          allBranchesAccess: _role == EmployeeRole.owner || _allBranchesAccess,
        );
      } else {
        await notifier.updateEmployee(
          id: widget.existing!.id,
          name: _nameCtrl.text,
          username: _userCtrl.text,
          phone: _phoneCtrl.text,
          email: _emailCtrl.text,
          role: _role,
          permissions: perms,
          newPin: _pinCtrl.text,
          assignedBranchId: _allBranchesAccess ? null : _assignedBranchId,
          allBranchesAccess: _role == EmployeeRole.owner || _allBranchesAccess,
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
    final isNew = widget.existing == null;

    return AlertDialog(
      title: Text(isNew ? 'Add employee' : 'Edit employee'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Full name *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _userCtrl,
                decoration: const InputDecoration(
                  labelText: 'Username (for sign in) *',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _phoneCtrl,
                      decoration: const InputDecoration(labelText: 'Phone'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _emailCtrl,
                      decoration: const InputDecoration(labelText: 'Email'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<EmployeeRole>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Role'),
                items: [
                  for (final r in EmployeeRole.values)
                    DropdownMenuItem(value: r, child: Text(r.label)),
                ],
                onChanged: (r) {
                  if (r == null) return;
                  setState(() {
                    _role = r;
                    _applyPreset(r.defaultPermissions);
                  });
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _pinCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: isNew
                      ? 'PIN / Password (min 4 chars) *'
                      : 'New PIN / Password (leave blank to keep existing)',
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Branch Access',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Access all branches'),
                subtitle: Text(
                  _role == EmployeeRole.owner
                      ? 'Owners always have access to every branch'
                      : 'Allow switching between outlets & all-branch reports',
                ),
                value: _role == EmployeeRole.owner ? true : _allBranchesAccess,
                onChanged: _role == EmployeeRole.owner
                    ? null
                    : (v) => setState(() => _allBranchesAccess = v),
              ),
              if (_role != EmployeeRole.owner && !_allBranchesAccess)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: DropdownButtonFormField<String>(
                    initialValue: _assignedBranchId,
                    decoration: const InputDecoration(
                      labelText: 'Assigned branch',
                    ),
                    items: [
                      for (final b
                          in ref.watch(branchesNotifierProvider).asData?.value ??
                              const <Branch>[])
                        DropdownMenuItem(
                          value: b.id,
                          child: Text('${b.name} (${b.code})'),
                        ),
                    ],
                    onChanged: (v) => setState(() => _assignedBranchId = v),
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                'Permissions',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Billing (POS)'),
                value: _canBill,
                onChanged: (v) => setState(() => _canBill = v),
              ),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Apply / override discounts'),
                value: _canDiscount,
                onChanged: (v) => setState(() => _canDiscount = v),
              ),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Sales & purchase returns'),
                value: _canReturn,
                onChanged: (v) => setState(() => _canReturn = v),
              ),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Purchases & supplier payments'),
                value: _canPurchase,
                onChanged: (v) => setState(() => _canPurchase = v),
              ),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Stock adjustments & physical count'),
                value: _canAdjustStock,
                onChanged: (v) => setState(() => _canAdjustStock = v),
              ),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('View financial & stock reports'),
                value: _canViewReports,
                onChanged: (v) => setState(() => _canViewReports = v),
              ),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Manage team & permissions'),
                value: _canManageUsers,
                onChanged: (v) => setState(() => _canManageUsers = v),
              ),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Settings & backup/restore'),
                value: _canManageSettings,
                onChanged: (v) => setState(() => _canManageSettings = v),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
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
