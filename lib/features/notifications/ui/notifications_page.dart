import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/widgets/status_pill.dart';
import 'package:autopharma/features/notifications/domain/notifications_notifier.dart';
import 'package:autopharma/features/notifications/domain/store_alert.dart';

/// Store alerts hub (§12): low-stock, near-expiry/expired, supplier dues,
/// customer dues, backup failure, and subscription renewal reminders.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  StoreAlertCategory? _category;
  bool _unreadOnly = false;
  bool _showDismissed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final asyncSummary = ref.watch(notificationsNotifierProvider);

    return asyncSummary.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(child: Text('Could not load alerts: $err')),
      data: (summary) {
        final baseList = _showDismissed ? summary.alerts : summary.active;
        final visible = [
          for (final a in baseList)
            if ((_category == null || a.category == _category) &&
                (!_unreadOnly || !a.isRead))
              a,
        ];

        final stockExpiryCount =
            summary.countFor(StoreAlertCategory.lowStock) +
            summary.countFor(StoreAlertCategory.expiry);
        final duesCount =
            summary.countFor(StoreAlertCategory.supplierPayment) +
            summary.countFor(StoreAlertCategory.customerDue);
        final systemCount =
            summary.countFor(StoreAlertCategory.backup) +
            summary.countFor(StoreAlertCategory.subscription);

        return RefreshIndicator(
          onRefresh: () =>
              ref.read(notificationsNotifierProvider.notifier).refresh(),
          color: tokens.primary,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final title = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Store Alerts',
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
                        'Live operational alerts for stock, expiry, dues, backups & subscription',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  );
                  final actions = Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: summary.unreadCount == 0
                            ? null
                            : () => ref
                                  .read(notificationsNotifierProvider.notifier)
                                  .markAllRead(),
                        icon: const Icon(Icons.done_all_outlined, size: 17),
                        label: const Text('Mark all read'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => setState(
                          () => _showDismissed = !_showDismissed,
                        ),
                        icon: Icon(
                          _showDismissed
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 17,
                        ),
                        label: Text(
                          _showDismissed ? 'Hide dismissed' : 'Show dismissed',
                        ),
                      ),
                      if (summary.alerts.any((a) => a.isDismissed))
                        TextButton(
                          onPressed: () => ref
                              .read(notificationsNotifierProvider.notifier)
                              .restoreDismissed(),
                          child: const Text('Restore dismissed'),
                        ),
                    ],
                  );
                  if (constraints.maxWidth < 720) {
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
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tokens.border),
                ),
                child: Wrap(
                  spacing: 28,
                  runSpacing: 12,
                  children: [
                    _AlertKpi(
                      label: 'UNREAD ALERTS',
                      value: '${summary.unreadCount}',
                      color: summary.unreadCount > 0
                          ? tokens.primary
                          : tokens.textPrimary,
                    ),
                    _AlertKpi(
                      label: 'CRITICAL',
                      value: '${summary.criticalCount}',
                      color: summary.criticalCount > 0
                          ? tokens.danger
                          : tokens.textPrimary,
                    ),
                    _AlertKpi(
                      label: 'STOCK & EXPIRY',
                      value: '$stockExpiryCount',
                      color: tokens.textPrimary,
                    ),
                    _AlertKpi(
                      label: 'DUES & SUPPLIERS',
                      value: '$duesCount',
                      color: tokens.textPrimary,
                    ),
                    _AlertKpi(
                      label: 'BACKUP & PLAN',
                      value: '$systemCount',
                      color: tokens.textPrimary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _FilterChip(
                    label: 'All (${baseList.length})',
                    selected: _category == null,
                    onTap: () => setState(() => _category = null),
                  ),
                  for (final cat in StoreAlertCategory.values)
                    _FilterChip(
                      label: '${cat.label} (${summary.countFor(cat)})',
                      selected: _category == cat,
                      onTap: () => setState(() => _category = cat),
                    ),
                  _FilterChip(
                    label: 'Unread only',
                    selected: _unreadOnly,
                    onTap: () => setState(() => _unreadOnly = !_unreadOnly),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (visible.isEmpty)
                Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: tokens.border),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.notifications_none_outlined,
                        size: 32,
                        color: tokens.textMuted,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'No matching alerts right now.',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (final alert in visible)
                  _AlertCard(
                    alert: alert,
                    onOpen: alert.actionRoute == null
                        ? null
                        : () {
                            ref
                                .read(notificationsNotifierProvider.notifier)
                                .markRead(alert.key);
                            context.push(alert.actionRoute!);
                          },
                    onMarkRead: alert.isRead
                        ? null
                        : () => ref
                              .read(notificationsNotifierProvider.notifier)
                              .markRead(alert.key),
                    onDismiss: alert.isDismissed
                        ? null
                        : () => ref
                              .read(notificationsNotifierProvider.notifier)
                              .dismiss(alert.key),
                  ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }
}

class _AlertKpi extends StatelessWidget {
  const _AlertKpi({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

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
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: tokens.textMuted,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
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
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? tokens.textPrimary : tokens.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? tokens.surface : tokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _AlertCard extends StatelessWidget {
  const _AlertCard({
    required this.alert,
    this.onOpen,
    this.onMarkRead,
    this.onDismiss,
  });

  final StoreAlert alert;
  final VoidCallback? onOpen;
  final VoidCallback? onMarkRead;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final sevColor = switch (alert.severity) {
      StoreAlertSeverity.critical => tokens.danger,
      StoreAlertSeverity.warning => tokens.warning,
      StoreAlertSeverity.info => tokens.info,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: alert.isRead ? tokens.border : sevColor.withValues(alpha: 0.45),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final body = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusPill(label: alert.severity.label, color: sevColor),
                  StatusPill(
                    label: alert.category.label,
                    color: tokens.textMuted,
                  ),
                  if (!alert.isRead)
                    StatusPill(label: 'Unread', color: tokens.primary),
                  Text(
                    dates.DateUtils.display(alert.timestamp),
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11.5,
                      color: tokens.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                alert.title,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14.5,
                  fontWeight: alert.isRead ? FontWeight.w600 : FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                alert.message,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12.5,
                  color: tokens.textSecondary,
                ),
              ),
            ],
          );

          final controls = Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (onOpen != null)
                FilledButton.tonal(
                  onPressed: onOpen,
                  child: Text(alert.actionLabel ?? 'Open'),
                ),
              if (onMarkRead != null)
                IconButton(
                  tooltip: 'Mark as read',
                  onPressed: onMarkRead,
                  icon: const Icon(Icons.mark_email_read_outlined, size: 18),
                ),
              if (onDismiss != null)
                IconButton(
                  tooltip: 'Dismiss alert',
                  onPressed: onDismiss,
                  icon: const Icon(Icons.close, size: 18),
                ),
            ],
          );

          if (constraints.maxWidth < 680) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [body, const SizedBox(height: 10), controls],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: body),
              const SizedBox(width: 14),
              controls,
            ],
          );
        },
      ),
    );
  }
}
