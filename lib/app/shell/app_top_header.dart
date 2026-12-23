import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/app/theme/theme_mode_provider.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/features/branches/domain/branch_notifier.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/employees/ui/permission_guard.dart';
import 'package:autopharma/features/notifications/domain/notifications_notifier.dart';

/// Reusable top header: current page title, date and a light/dark toggle.
class AppTopHeader extends ConsumerWidget {
  const AppTopHeader({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final themeMode = ref.watch(themeModeProvider);
    final isDark = themeMode == ThemeMode.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 620;
        return Container(
          padding: EdgeInsets.fromLTRB(compact ? 14 : 24, 12, compact ? 12 : 20, 12),
          decoration: BoxDecoration(
            color: tokens.background,
            border: Border(bottom: BorderSide(color: tokens.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                        letterSpacing: -0.3,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dates.DateUtils.fullDay(DateTime.now()),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: tokens.textSecondary,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _BranchSwitcherPill(ref: ref, compact: compact),
              const SizedBox(width: 4),
              _AlertsBellButton(ref: ref),
              _HeaderIconButton(
                tooltip: isDark
                    ? 'Switch to light theme'
                    : 'Switch to dark theme',
                icon: isDark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
                onPressed: () => ref.read(themeModeProvider.notifier).toggle(),
              ),
              const SizedBox(width: 4),
              _UserSessionPill(ref: ref, compact: compact),
            ],
          ),
        );
      },
    );
  }
}

class _BranchSwitcherPill extends StatelessWidget {
  const _BranchSwitcherPill({required this.ref, required this.compact});

  final WidgetRef ref;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final auth = ref.watch(authNotifierProvider).asData?.value;
    final user = auth?.currentUser;
    final activeId = ref.watch(activeBranchIdProvider);
    final branches =
        ref.watch(branchesNotifierProvider).asData?.value ?? const <Branch>[];
    final activeBranches = branches.where((b) => b.isActive).toList();
    final matched = activeBranches.where((b) => b.id == activeId).firstOrNull;
    final currentName = matched?.name ?? BranchConstants.mainBranchName;
    final displayText = compact
        ? (matched?.code ?? BranchConstants.mainBranchCode)
        : currentName;
    final canSwitch = BranchConstants.canAccessAllBranches(user);

    return PopupMenuButton<String>(
      tooltip: canSwitch
          ? 'Switch active branch'
          : 'Assigned branch ($currentName)',
      onSelected: (value) {
        if (value == '__manage__') {
          context.go('/branches');
          return;
        }
        try {
          ref.read(activeBranchIdProvider.notifier).setBranch(value);
        } on Exception catch (e) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(e.toString())));
        }
      },
      itemBuilder: (context) => [
        if (canSwitch)
          for (final b in activeBranches)
            PopupMenuItem(
              value: b.id,
              child: Row(
                children: [
                  Icon(
                    b.id == activeId
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 16,
                    color: b.id == activeId ? tokens.primary : tokens.textMuted,
                  ),
                  const SizedBox(width: 8),
                  Text('${b.name} (${b.code})'),
                ],
              ),
            ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: '__manage__',
          child: Row(
            children: [
              Icon(Icons.store_mall_directory_outlined, size: 17),
              SizedBox(width: 8),
              Text('Manage branches & transfers'),
            ],
          ),
        ),
      ],
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: tokens.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.storefront_outlined,
              size: 15,
              color: tokens.primary,
            ),
            const SizedBox(width: 5),
            Text(
              displayText,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlertsBellButton extends StatelessWidget {
  const _AlertsBellButton({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final summary = ref.watch(notificationsNotifierProvider).asData?.value;
    final unread = summary?.unreadCount ?? 0;
    final hasCritical = (summary?.criticalCount ?? 0) > 0;

    return Tooltip(
      message: unread > 0 ? '$unread unread store alert(s)' : 'Store alerts',
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.go('/notifications'),
        child: SizedBox(
          width: 36,
          height: 36,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                unread > 0
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_outlined,
                size: 19,
                color: unread > 0 ? tokens.textPrimary : tokens.textSecondary,
              ),
              if (unread > 0)
                Positioned(
                  right: 3,
                  top: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: hasCritical ? tokens.danger : tokens.primary,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    constraints: const BoxConstraints(minWidth: 15),
                    child: Text(
                      unread > 99 ? '99+' : '$unread',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.surface,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UserSessionPill extends StatelessWidget {
  const _UserSessionPill({required this.ref, required this.compact});

  final WidgetRef ref;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final auth = ref.watch(authNotifierProvider).asData?.value;
    final user = auth?.currentUser;
    final label = user == null
        ? 'PH'
        : compact
        ? user.name.split(' ').first
        : '${user.name} · ${EmployeeRole.fromDb(user.role).label}';

    return PopupMenuButton<String>(
      tooltip: 'Active employee & session',
      onSelected: (action) async {
        switch (action) {
          case 'switch':
            await showSwitchUserDialog(context, ref);
          case 'team':
            if (context.mounted) context.go('/employees');
          case 'lock':
            await ref.read(authNotifierProvider.notifier).lockSession();
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: 'switch',
          child: Row(
            children: [
              Icon(Icons.switch_account_outlined, size: 17),
              SizedBox(width: 8),
              Text('Switch employee'),
            ],
          ),
        ),
        if (auth?.can(AppPermission.manageUsers) ?? false)
          const PopupMenuItem(
            value: 'team',
            child: Row(
              children: [
                Icon(Icons.badge_outlined, size: 17),
                SizedBox(width: 8),
                Text('Team & Access'),
              ],
            ),
          ),
        const PopupMenuItem(
          value: 'lock',
          child: Row(
            children: [
              Icon(Icons.lock_outline, size: 17),
              SizedBox(width: 8),
              Text('Lock / Sign out'),
            ],
          ),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: tokens.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.person_outline, size: 15, color: tokens.primary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    required this.icon,
    required this.onPressed,
    required this.tooltip,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Tooltip(
      message: tooltip,
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(icon, size: 19, color: tokens.textSecondary),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        splashRadius: 18,
      ),
    );
  }
}
