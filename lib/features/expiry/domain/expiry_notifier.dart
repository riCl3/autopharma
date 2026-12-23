import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/features/expiry/data/expiry_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_notifier.dart';

class ExpiryNotifier extends AsyncNotifier<ExpirySnapshot> {
  @override
  Future<ExpirySnapshot> build() {
    ref.watch(inventoryNotifierProvider);
    return ref.read(expiryRepositoryProvider).getSnapshot();
  }
}

final expiryRepositoryProvider = Provider<ExpiryRepository>((ref) {
  return ExpiryRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(inventoryRepositoryProvider),
  );
});

final expiryNotifierProvider =
    AsyncNotifierProvider<ExpiryNotifier, ExpirySnapshot>(ExpiryNotifier.new);
