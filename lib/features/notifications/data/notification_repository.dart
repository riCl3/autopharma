import 'package:drift/drift.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/inventory/domain/low_stock_service.dart';
import 'package:autopharma/features/notifications/domain/store_alert.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';

/// Pure alert generator: transforms operational DB rows into deterministic,
/// prioritized [StoreAlert] items covering all §12 store alert categories.
NotificationsSummary buildStoreAlerts({
  required List<InventoryItem> inventoryItems,
  required List<PendingPurchase> pendingPurchases,
  required List<Customer> customers,
  required List<Sale> sales,
  required List<SaleReturn> saleReturns,
  required List<CustomerPayment> customerPayments,
  required StoreSetting? settings,
  List<NotificationReceipt> receipts = const [],
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final today = DateUtils.startOfDay(clock);
  final receiptByKey = {for (final r in receipts) r.alertKey: r};
  final expiryWindow = settings?.expiryAlertDays ?? 30;
  final raw = <StoreAlert>[];

  // 1. Low-stock alerts
  for (final alert in LowStockService.alertsForItems(inventoryItems)) {
    final outOfStock = alert.usableUnits <= 0;
    final key =
        'low_stock:${alert.medicine.id}:${outOfStock ? 'out' : 'low'}';
    raw.add(
      StoreAlert(
        key: key,
        category: StoreAlertCategory.lowStock,
        severity: outOfStock
            ? StoreAlertSeverity.critical
            : StoreAlertSeverity.warning,
        title: outOfStock
            ? '${alert.medicine.name} is out of stock'
            : '${alert.medicine.name} running low',
        message: outOfStock
            ? '0 usable units remaining (min level ${alert.medicine.minStockLevel}).'
            : '${alert.usableUnits} usable units left (min level ${alert.medicine.minStockLevel}, short by ${alert.shortfall}).',
        timestamp: alert.medicine.updatedAt,
        actionRoute: '/inventory',
        actionLabel: 'Review stock',
      ),
    );
  }

  // 2. Near-expiry and expired-stock alerts
  for (final item in inventoryItems) {
    for (final batch in item.batches) {
      if (batch.quantity <= 0) continue;
      final expiry = batch.expiryDate;
      if (expiry == null) continue;
      final expDay = DateUtils.startOfDay(expiry);
      if (expiry.isBefore(today)) {
        final daysPast = today.difference(expDay).inDays;
        raw.add(
          StoreAlert(
            key: 'expired:${batch.id}',
            category: StoreAlertCategory.expiry,
            severity: StoreAlertSeverity.critical,
            title: '${item.medicine.name} (${batch.batchNumber}) expired',
            message:
                '${batch.quantity} units expired on ${DateUtils.display(expiry)} ($daysPast day(s) ago). Keep off billing and write off or return.',
            timestamp: expiry,
            actionRoute: '/expiry',
            actionLabel: 'Manage expiry',
          ),
        );
      } else {
        final daysLeft = expDay.difference(today).inDays;
        if (daysLeft <= expiryWindow) {
          raw.add(
            StoreAlert(
              key: 'near_expiry:${batch.id}',
              category: StoreAlertCategory.expiry,
              severity: daysLeft <= 15
                  ? StoreAlertSeverity.critical
                  : StoreAlertSeverity.warning,
              title:
                  '${item.medicine.name} (${batch.batchNumber}) expires in $daysLeft day(s)',
              message:
                  '${batch.quantity} units expiring on ${DateUtils.display(expiry)}.',
              timestamp: expiry,
              actionRoute: '/expiry',
              actionLabel: 'View expiry',
            ),
          );
        }
      }
    }
  }

  // 3. Pending supplier payment reminders
  for (final pending in pendingPurchases) {
    final dueCents = pending.dueCents;
    if (dueCents <= 0) continue;
    final p = pending.purchase;
    final dueDate = p.dueDate;
    final StoreAlertSeverity sev;
    final String statusText;
    if (dueDate != null) {
      final dueDay = DateUtils.startOfDay(dueDate);
      final delta = dueDay.difference(today).inDays;
      if (delta < 0) {
        sev = StoreAlertSeverity.critical;
        statusText =
            'Overdue by ${delta.abs()} day(s) (due ${DateUtils.display(dueDate)})';
      } else if (delta <= 7) {
        sev = StoreAlertSeverity.warning;
        statusText = delta == 0
            ? 'Due today (${DateUtils.display(dueDate)})'
            : 'Due in $delta day(s) (${DateUtils.display(dueDate)})';
      } else {
        sev = StoreAlertSeverity.info;
        statusText = 'Due ${DateUtils.display(dueDate)}';
      }
    } else {
      sev = StoreAlertSeverity.info;
      statusText = 'Invoice dated ${DateUtils.display(p.invoiceDate)}';
    }
    raw.add(
      StoreAlert(
        key: 'supplier_due:${p.id}',
        category: StoreAlertCategory.supplierPayment,
        severity: sev,
        title:
            'Supplier payment due: ${pending.supplierName} (${p.docNumber})',
        message:
            '${CurrencyUtils.format(dueCents)} remaining of ${CurrencyUtils.format(p.totalCents)}. $statusText.',
        timestamp: dueDate ?? p.invoiceDate,
        actionRoute: '/purchases/${p.id}',
        actionLabel: 'Pay supplier',
        amountCents: dueCents,
      ),
    );
  }

  // 4. Customer due reminders
  final salesByCust = <String, List<Sale>>{};
  for (final s in sales) {
    if (s.status == 'completed' && s.customerId != null) {
      salesByCust.putIfAbsent(s.customerId!, () => []).add(s);
    }
  }
  final returnsByCust = <String, int>{};
  for (final r in saleReturns) {
    if (r.customerId != null && r.refundMode == 'credit') {
      returnsByCust[r.customerId!] =
          (returnsByCust[r.customerId!] ?? 0) + r.totalCents;
    }
  }
  final paymentsByCust = <String, int>{};
  for (final p in customerPayments) {
    paymentsByCust[p.customerId] =
        (paymentsByCust[p.customerId] ?? 0) + p.amountCents;
  }

  for (final c in customers) {
    final cSales = salesByCust[c.id] ?? const <Sale>[];
    final billed = cSales.fold<int>(0, (s, x) => s + x.totalCents);
    final posPaid = cSales.fold<int>(0, (s, x) => s + x.paidCents);
    final outstanding =
        c.openingBalanceCents +
        billed -
        posPaid -
        (returnsByCust[c.id] ?? 0) -
        (paymentsByCust[c.id] ?? 0);
    if (outstanding <= 0) continue;

    final lastBillDate = cSales.isEmpty
        ? c.createdAt
        : cSales
              .map((s) => s.saleDate)
              .reduce((a, b) => a.isAfter(b) ? a : b);

    raw.add(
      StoreAlert(
        key: 'customer_due:${c.id}',
        category: StoreAlertCategory.customerDue,
        severity: StoreAlertSeverity.warning,
        title: 'Customer due: ${c.name}',
        message:
            'Pending balance of ${CurrencyUtils.format(outstanding)}'
            '${c.phone != null && c.phone!.isNotEmpty ? ' · ${c.phone}' : ''}.',
        timestamp: lastBillDate,
        actionRoute: '/customers/${c.id}',
        actionLabel: 'Collect due',
        amountCents: outstanding,
      ),
    );
  }

  // 5. Backup failure / overdue alerts
  if (settings != null) {
    if (settings.lastBackupStatus == 'failed') {
      raw.add(
        StoreAlert(
          key: 'backup_failed:${settings.updatedAt.millisecondsSinceEpoch}',
          category: StoreAlertCategory.backup,
          severity: StoreAlertSeverity.critical,
          title: 'Last database backup failed',
          message:
              settings.lastBackupError ??
              'Open Settings to run a manual backup and check storage permissions.',
          timestamp: settings.updatedAt,
          actionRoute: '/settings',
          actionLabel: 'Open backup settings',
        ),
      );
    } else if (settings.autoBackupEnabled && settings.lastBackupAt != null) {
      final elapsedHours = clock.difference(settings.lastBackupAt!).inHours;
      if (elapsedHours >= settings.autoBackupIntervalHours * 2) {
        raw.add(
          StoreAlert(
            key: 'backup_overdue:${DateUtils.iso(today)}',
            category: StoreAlertCategory.backup,
            severity: StoreAlertSeverity.warning,
            title: 'Automatic backup overdue',
            message:
                'Last backup was ${DateUtils.displayTime(settings.lastBackupAt!)} ($elapsedHours hrs ago).',
            timestamp: settings.lastBackupAt!,
            actionRoute: '/settings',
            actionLabel: 'Backup now',
          ),
        );
      }
    }

    // 6. Subscription renewal reminders
    final expiresAt = settings.subscriptionExpiresAt;
    if (expiresAt != null) {
      final expDay = DateUtils.startOfDay(expiresAt);
      final daysLeft = expDay.difference(today).inDays;
      final window = settings.subscriptionReminderDays;
      if (daysLeft < 0) {
        raw.add(
          StoreAlert(
            key: 'subscription:${DateUtils.iso(expDay)}',
            category: StoreAlertCategory.subscription,
            severity: StoreAlertSeverity.critical,
            title: '${settings.subscriptionPlanName} subscription expired',
            message:
                'Expired ${daysLeft.abs()} day(s) ago on ${DateUtils.display(expiresAt)}. Update your renewal date in Settings.',
            timestamp: expiresAt,
            actionRoute: '/settings',
            actionLabel: 'Update plan',
          ),
        );
      } else if (daysLeft <= window) {
        raw.add(
          StoreAlert(
            key: 'subscription:${DateUtils.iso(expDay)}',
            category: StoreAlertCategory.subscription,
            severity: daysLeft <= 3
                ? StoreAlertSeverity.critical
                : StoreAlertSeverity.warning,
            title: daysLeft == 0
                ? '${settings.subscriptionPlanName} subscription renews today'
                : '${settings.subscriptionPlanName} subscription expires in $daysLeft day(s)',
            message:
                'Renewal due on ${DateUtils.display(expiresAt)}. Keep uninterrupted access to all modules.',
            timestamp: expiresAt,
            actionRoute: '/settings',
            actionLabel: 'Manage plan',
          ),
        );
      }
    }
  }

  final hydrated = [
    for (final a in raw)
      a.copyWith(
        isRead: receiptByKey[a.key] != null,
        isDismissed: receiptByKey[a.key]?.status == 'dismissed',
      ),
  ];

  hydrated.sort((a, b) {
    if (a.isRead != b.isRead) return a.isRead ? 1 : -1;
    final sev = a.severity.rank.compareTo(b.severity.rank);
    if (sev != 0) return sev;
    return b.timestamp.compareTo(a.timestamp);
  });

  return NotificationsSummary(alerts: hydrated);
}

abstract class NotificationRepository {
  Future<NotificationsSummary> getAlerts();
  Future<void> markRead(String alertKey);
  Future<void> markAllRead(Iterable<String> alertKeys);
  Future<void> dismiss(String alertKey);
  Future<void> restoreDismissed();
}

class NotificationRepositoryImpl implements NotificationRepository {
  NotificationRepositoryImpl(
    this._db,
    this._inventoryRepo,
    this._purchaseRepo,
  );

  final AppDatabase _db;
  final InventoryRepository _inventoryRepo;
  final PurchaseRepository _purchaseRepo;

  @override
  Future<NotificationsSummary> getAlerts() async {
    final inventoryItems = await _inventoryRepo.getInventoryItems();
    final pendingPurchases = await _purchaseRepo.getPendingPurchases();
    final customers = await _db.select(_db.customers).get();
    final sales = await _db.select(_db.sales).get();
    final saleReturns = await _db.select(_db.saleReturns).get();
    final customerPayments = await _db.select(_db.customerPayments).get();
    final settings = await (_db.select(
      _db.storeSettings,
    )..where((s) => s.id.equals('default'))).getSingleOrNull();
    final receipts = await _db.select(_db.notificationReceipts).get();

    return buildStoreAlerts(
      inventoryItems: inventoryItems,
      pendingPurchases: pendingPurchases,
      customers: customers,
      sales: sales,
      saleReturns: saleReturns,
      customerPayments: customerPayments,
      settings: settings,
      receipts: receipts,
    );
  }

  @override
  Future<void> markRead(String alertKey) async {
    final existing = await (_db.select(
      _db.notificationReceipts,
    )..where((r) => r.alertKey.equals(alertKey))).getSingleOrNull();
    if (existing?.status == 'dismissed') return;
    await _db
        .into(_db.notificationReceipts)
        .insertOnConflictUpdate(
          NotificationReceiptsCompanion.insert(
            alertKey: alertKey,
            status: const Value('read'),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  @override
  Future<void> markAllRead(Iterable<String> alertKeys) async {
    await _db.transaction(() async {
      for (final key in alertKeys) {
        await markRead(key);
      }
    });
  }

  @override
  Future<void> dismiss(String alertKey) async {
    await _db
        .into(_db.notificationReceipts)
        .insertOnConflictUpdate(
          NotificationReceiptsCompanion.insert(
            alertKey: alertKey,
            status: const Value('dismissed'),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  @override
  Future<void> restoreDismissed() async {
    await (_db.delete(
      _db.notificationReceipts,
    )..where((r) => r.status.equals('dismissed'))).go();
  }
}
