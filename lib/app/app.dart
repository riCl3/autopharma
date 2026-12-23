import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/app/routes.dart';
import 'package:autopharma/app/theme/app_theme.dart';
import 'package:autopharma/app/theme/theme_mode_provider.dart';
import 'package:autopharma/core/logging/diagnostics.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/employees/ui/login_screen.dart';
import 'package:autopharma/features/settings/domain/settings_notifier.dart';

/// Root application widget. Wires GoRouter and the light/dark theme, and
/// reports the current route and lifecycle state to diagnostics.
class AutopharmaApp extends ConsumerStatefulWidget {
  const AutopharmaApp({super.key});

  @override
  ConsumerState<AutopharmaApp> createState() => _AutopharmaAppState();
}

class _AutopharmaAppState extends ConsumerState<AutopharmaApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appRouter.routerDelegate.addListener(_onRouteChanged);
    _onRouteChanged();
    Future.microtask(() async {
      await ref.read(settingsNotifierProvider.future);
      await ref.read(settingsNotifierProvider.notifier).runAutoBackupIfDue();
    });
  }

  @override
  void dispose() {
    appRouter.routerDelegate.removeListener(_onRouteChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onRouteChanged() {
    try {
      final uri = appRouter.routerDelegate.currentConfiguration.uri;
      Diagnostics.instance.setScreen(uri.path);
    } catch (_) {
      // Routing is not ready yet; the next change reports the screen.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final diagnostics = Diagnostics.instance;
    switch (state) {
      case AppLifecycleState.resumed:
        diagnostics.info('app.resumed', category: 'lifecycle');
      case AppLifecycleState.inactive:
        diagnostics.info(
          'app.inactive',
          category: 'lifecycle',
          data: {'state': state.name},
        );
      case AppLifecycleState.hidden:
        diagnostics.info(
          'app.hidden',
          category: 'lifecycle',
          data: {'state': state.name},
        );
      case AppLifecycleState.paused:
        diagnostics.info(
          'app.paused',
          category: 'lifecycle',
          data: {'state': state.name},
        );
        unawaited(diagnostics.flush());
      case AppLifecycleState.detached:
        unawaited(diagnostics.endSession());
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final auth = ref.watch(authNotifierProvider).asData?.value;
    final isLocked = auth?.isLocked ?? false;
    return MaterialApp.router(
      title: 'Pharmaxy',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      routerConfig: appRouter,
      debugShowCheckedModeBanner: false,
      builder: (context, child) =>
          isLocked ? const LoginScreen() : (child ?? const SizedBox.shrink()),
    );
  }
}
