import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/logging/diagnostics.dart';

/// Riverpod observer that records provider failures (Riverpod 3 calls
/// [providerDidFail] when a provider throws or emits an async error).
final class DiagnosticsProviderObserver extends ProviderObserver {
  const DiagnosticsProviderObserver();

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    final name = context.provider.name;
    Diagnostics.instance.recordError(
      error,
      stackTrace,
      source: 'provider_error',
      category: 'provider',
      handled: true,
      context: 'riverpod provider "$name"',
      data: {'provider': name},
    );
  }
}
