import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';

/// Quick modal allowing staff to switch accounts at the counter with PIN.
Future<bool> showSwitchUserDialog(BuildContext context, WidgetRef ref) async {
  final activeUsers = await ref.read(employeeRepositoryProvider).getActive();
  if (!context.mounted) return false;

  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _SwitchUserDialog(users: activeUsers),
  );
  return result ?? false;
}

class _SwitchUserDialog extends ConsumerStatefulWidget {
  const _SwitchUserDialog({required this.users});

  final List<Employee> users;

  @override
  ConsumerState<_SwitchUserDialog> createState() => _SwitchUserDialogState();
}

class _SwitchUserDialogState extends ConsumerState<_SwitchUserDialog> {
  final _userCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.users.isNotEmpty) {
      _userCtrl.text = widget.users.first.username;
    }
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authNotifierProvider.notifier)
          .switchUser(_userCtrl.text, _pinCtrl.text);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AlertDialog(
      title: const Text('Switch employee'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.users.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final u in widget.users)
                    ActionChip(
                      label: Text(
                        '${u.name} (${EmployeeRole.fromDb(u.role).label})',
                      ),
                      onPressed: () =>
                          setState(() => _userCtrl.text = u.username),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _userCtrl,
              decoration: const InputDecoration(labelText: 'Username'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pinCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'PIN / Password'),
              onSubmitted: (_) => _submit(),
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
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Signing in…' : 'Sign in'),
        ),
      ],
    );
  }
}

/// Guards a page or section against [permission]. When [authNotifierProvider]
/// has resolved and the active employee lacks [permission], renders a clear
/// access-restricted card with a Switch User action instead of throwing.
class PermissionGuard extends ConsumerWidget {
  const PermissionGuard({
    super.key,
    required this.permission,
    required this.featureName,
    required this.child,
  });

  final AppPermission permission;
  final String featureName;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authNotifierProvider).asData?.value;
    if (auth == null || auth.can(permission)) {
      return child;
    }
    final tokens = context.tokens;
    final user = auth.currentUser;
    final roleLabel = user == null
        ? 'Signed out'
        : EmployeeRole.fromDb(user.role).label;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tokens.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 36, color: tokens.warning),
              const SizedBox(height: 12),
              Text(
                'Access Restricted',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Your current account (${user?.name ?? 'Guest'} · $roleLabel) '
                'does not have permission for $featureName (${permission.label}).',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: tokens.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => showSwitchUserDialog(context, ref),
                icon: const Icon(Icons.switch_account_outlined, size: 18),
                label: const Text('Switch employee'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
