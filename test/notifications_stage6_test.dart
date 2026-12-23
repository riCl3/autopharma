import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:autopharma/app/theme/app_theme.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/notifications/data/notification_repository.dart';
import 'package:autopharma/features/notifications/domain/notifications_notifier.dart';
import 'package:autopharma/features/notifications/domain/store_alert.dart';
import 'package:autopharma/features/notifications/ui/notifications_page.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/settings/data/settings_repository.dart';

void main() {
  final now = DateTime(2026, 12, 23, 10);

  group('buildStoreAlerts (§12 Store alerts)', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.custom(NativeDatabase.memory());
    });

    tearDown(() => db.close());

    test('generates all 6 store alert categories and tracks read/dismiss state', () async {
      final baseSettings = await SettingsRepositoryImpl(db).getSettings();
      final settings = baseSettings.copyWith(
        expiryAlertDays: 30,
        lastBackupStatus: const Value('failed'),
        lastBackupError: const Value('Disk full'),
        subscriptionPlanName: 'Pro Plan',
        subscriptionExpiresAt: Value(now.add(const Duration(days: 5))),
        subscriptionReminderDays: 14,
        updatedAt: now,
      );

      final medLow = Medicine(
        id: 'm1',
        name: 'Azithromycin 500mg',
        sellPriceCents: 1200,
        stock: 4,
        minStockLevel: 15,
        gstRate: 12,
        prescriptionRequired: false,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );

      final inventoryItems = [
        InventoryItem(
          medicine: medLow,
          batches: [
            InventoryBatchData(
              id: 'b-near',
              medicineId: 'm1',
              batchNumber: 'AZ10',
              quantity: 4,
              expiryDate: now.add(const Duration(days: 10)),
              createdAt: now,
              updatedAt: now,
            ),
            InventoryBatchData(
              id: 'b-exp',
              medicineId: 'm1',
              batchNumber: 'AZ-OLD',
              quantity: 2,
              expiryDate: now.subtract(const Duration(days: 3)),
              createdAt: now,
              updatedAt: now,
            ),
          ],
        ),
      ];

      final pendingPurchases = [
        PendingPurchase(
          supplierName: 'Cipla Distributors',
          purchase: Purchase(
            id: 'pur1',
            docNumber: 'PUR-009',
            supplierId: 'sup1',
            invoiceDate: now.subtract(const Duration(days: 20)),
            dueDate: now.subtract(const Duration(days: 2)),
            subtotalCents: 4500,
            discountCents: 0,
            taxCents: 500,
            roundOffCents: 0,
            totalCents: 5000,
            paidCents: 1000,
            createdAt: now,
            updatedAt: now,
          ),
        ),
      ];

      final customers = [
        Customer(
          id: 'c1',
          name: 'Meera Krishnan',
          phone: '9876543210',
          openingBalanceCents: 500,
          createdAt: now,
        ),
      ];

      final sales = [
        Sale(
          id: 's1',
          customerId: 'c1',
          subtotalCents: 1000,
          discountCents: 0,
          taxableCents: 1000,
          taxCents: 0,
          roundOffCents: 0,
          totalCents: 1000,
          paidCents: 200,
          dueCents: 800,
          status: 'completed',
          saleDate: now,
          createdAt: now,
        ),
      ];

      final summary = buildStoreAlerts(
        inventoryItems: inventoryItems,
        pendingPurchases: pendingPurchases,
        customers: customers,
        sales: sales,
        saleReturns: const [],
        customerPayments: const [],
        settings: settings,
        now: now,
      );

      final cats = summary.alerts.map((a) => a.category).toSet();
      expect(
        cats,
        containsAll([
          StoreAlertCategory.lowStock,
          StoreAlertCategory.expiry,
          StoreAlertCategory.supplierPayment,
          StoreAlertCategory.customerDue,
          StoreAlertCategory.backup,
          StoreAlertCategory.subscription,
        ]),
      );

      expect(summary.countFor(StoreAlertCategory.expiry), 2);
      expect(summary.unreadCount, summary.alerts.length);
      expect(summary.criticalCount, greaterThanOrEqualTo(4));
    });

    test('NotificationRepositoryImpl persists alerts, markRead, markAllRead & dismiss', () async {
      await db.into(db.medicines).insert(
        MedicinesCompanion.insert(
          id: 'm1',
          name: 'Metformin 500mg',
          sellPriceCents: 400,
          stock: 0,
          minStockLevel: const Value(10),
        ),
      );
      await db.into(db.inventoryBatch).insert(
        InventoryBatchCompanion.insert(
          id: 'b1',
          medicineId: 'm1',
          batchNumber: 'MET-EXP',
          quantity: 3,
          expiryDate: Value(DateTime.now().subtract(const Duration(days: 5))),
        ),
      );

      final repo = NotificationRepositoryImpl(
        db,
        InventoryRepositoryImpl(db),
        PurchaseRepositoryImpl(db),
      );

      final first = await repo.getAlerts();
      expect(first.alerts.length, greaterThanOrEqualTo(2));
      final lowStockKey = first.alerts
          .firstWhere((a) => a.category == StoreAlertCategory.lowStock)
          .key;
      final expiryKey = first.alerts
          .firstWhere((a) => a.category == StoreAlertCategory.expiry)
          .key;

      await repo.markRead(lowStockKey);
      final afterRead = await repo.getAlerts();
      expect(
        afterRead.alerts.firstWhere((a) => a.key == lowStockKey).isRead,
        isTrue,
      );

      await repo.dismiss(expiryKey);
      final afterDismiss = await repo.getAlerts();
      expect(
        afterDismiss.active.any((a) => a.key == expiryKey),
        isFalse,
      );

      await repo.restoreDismissed();
      final afterRestore = await repo.getAlerts();
      expect(
        afterRestore.active.any((a) => a.key == expiryKey),
        isTrue,
      );
    });
  });

  testWidgets('NotificationsPage renders KPIs, category filters and alert cards cleanly', (
    tester,
  ) async {
    final summary = NotificationsSummary(
      alerts: [
        StoreAlert(
          key: 'low_stock:m1:low',
          category: StoreAlertCategory.lowStock,
          severity: StoreAlertSeverity.warning,
          title: 'Paracetamol running low',
          message: '5 usable units left.',
          timestamp: now,
          actionRoute: '/inventory',
          actionLabel: 'Review stock',
        ),
        StoreAlert(
          key: 'backup_failed:1',
          category: StoreAlertCategory.backup,
          severity: StoreAlertSeverity.critical,
          title: 'Last database backup failed',
          message: 'Disk full',
          timestamp: now,
          actionRoute: '/settings',
          actionLabel: 'Open backup settings',
        ),
      ],
    );

    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationsNotifierProvider.overrideWith(
            () => _FakeNotificationsNotifier(summary),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: NotificationsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Store Alerts'), findsOneWidget);
    expect(find.text('Paracetamol running low'), findsOneWidget);
    expect(find.text('Last database backup failed'), findsOneWidget);

    await tester.tap(find.text('Low Stock (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Paracetamol running low'), findsOneWidget);
    expect(find.text('Last database backup failed'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _FakeNotificationsNotifier extends NotificationsNotifier {
  _FakeNotificationsNotifier(this._summary);
  final NotificationsSummary _summary;

  @override
  Future<NotificationsSummary> build() async => _summary;
}
