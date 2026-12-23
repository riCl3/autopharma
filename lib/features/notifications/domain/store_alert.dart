/// Alert categories required by §12 Store alerts.
enum StoreAlertCategory {
  lowStock('Low Stock'),
  expiry('Expiry & Expired'),
  supplierPayment('Supplier Dues'),
  customerDue('Customer Dues'),
  backup('Backup Alerts'),
  subscription('Subscription');

  const StoreAlertCategory(this.label);
  final String label;
}

enum StoreAlertSeverity {
  critical('Critical', 0),
  warning('Warning', 1),
  info('Info', 2);

  const StoreAlertSeverity(this.label, this.rank);
  final String label;
  final int rank;
}

/// One live store alert computed from local operational data + receipt state.
class StoreAlert {
  const StoreAlert({
    required this.key,
    required this.category,
    required this.severity,
    required this.title,
    required this.message,
    required this.timestamp,
    this.actionRoute,
    this.actionLabel,
    this.amountCents,
    this.isRead = false,
    this.isDismissed = false,
  });

  final String key;
  final StoreAlertCategory category;
  final StoreAlertSeverity severity;
  final String title;
  final String message;
  final DateTime timestamp;
  final String? actionRoute;
  final String? actionLabel;
  final int? amountCents;
  final bool isRead;
  final bool isDismissed;

  StoreAlert copyWith({bool? isRead, bool? isDismissed}) => StoreAlert(
    key: key,
    category: category,
    severity: severity,
    title: title,
    message: message,
    timestamp: timestamp,
    actionRoute: actionRoute,
    actionLabel: actionLabel,
    amountCents: amountCents,
    isRead: isRead ?? this.isRead,
    isDismissed: isDismissed ?? this.isDismissed,
  );
}

class NotificationsSummary {
  const NotificationsSummary({required this.alerts});

  final List<StoreAlert> alerts;

  List<StoreAlert> get active =>
      alerts.where((a) => !a.isDismissed).toList(growable: false);

  int get unreadCount => active.where((a) => !a.isRead).length;

  int get criticalCount =>
      active.where((a) => a.severity == StoreAlertSeverity.critical).length;

  int countFor(StoreAlertCategory category) =>
      active.where((a) => a.category == category).length;
}
