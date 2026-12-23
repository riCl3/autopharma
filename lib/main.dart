import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/app/app.dart';
import 'package:autopharma/core/logging/diagnostics.dart';
import 'package:autopharma/core/logging/diagnostics_config.dart';
import 'package:autopharma/core/logging/diagnostics_observer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final diagnostics = Diagnostics.instance;
  await diagnostics.init(DiagnosticsConfig.fromEnvironment());

  runZonedGuarded(
    () {
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (previousOnError != null) {
          previousOnError(details);
        } else {
          FlutterError.presentError(details);
        }
        diagnostics.recordFlutterError(details);
      };

      ui.PlatformDispatcher.instance.onError = (error, stack) {
        diagnostics.recordError(
          error,
          stack,
          source: 'platform_error',
          handled: false,
        );
        return true;
      };

      runApp(
        ProviderScope(
          observers: const [DiagnosticsProviderObserver()],
          child: const AutopharmaApp(),
        ),
      );
    },
    (error, stack) {
      diagnostics.recordError(
        error,
        stack,
        source: 'async_error',
        handled: false,
      );
    },
  );
}
