import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';
import 'package:autopharma/features/notifications/data/notification_repository.dart';
import 'package:autopharma/features/notifications/domain/store_alert.dart';
import 'package:autopharma/features/purchases/domain/purchase_notifier.dart';

final notificationRepositoryProvider = Provider<NotificationRepository>((ref) {
  return NotificationRepositoryImpl(
    ref.watch(appDatabaseProvider),
    ref.watch(inventoryRepositoryProvider),
    ref.watch(purchaseRepositoryProvider),
  );
});

class NotificationsNotifier extends AsyncNotifier<NotificationsSummary> {
  NotificationRepository get _repo => ref.read(notificationRepositoryProvider);

  @override
  Future<NotificationsSummary> build() => _repo.getAlerts();

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  Future<void> markRead(String alertKey) async {
    await _repo.markRead(alertKey);
    ref.invalidateSelf();
  }

  Future<void> markAllRead() async {
    final current = state.asData?.value;
    if (current == null) return;
    await _repo.markAllRead(current.active.map((a) => a.key));
    ref.invalidateSelf();
  }

  Future<void> dismiss(String alertKey) async {
    await _repo.dismiss(alertKey);
    ref.invalidateSelf();
  }

  Future<void> restoreDismissed() async {
    await _repo.restoreDismissed();
    ref.invalidateSelf();
  }
}

final notificationsNotifierProvider =
    AsyncNotifierProvider<NotificationsNotifier, NotificationsSummary>(
      NotificationsNotifier.new,
    );
