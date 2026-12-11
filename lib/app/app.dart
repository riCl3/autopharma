import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/app/routes.dart';
import 'package:autopharma/app/theme/app_theme.dart';
import 'package:autopharma/app/theme/theme_mode_provider.dart';

/// Root application widget. Wires GoRouter and the light/dark theme.
class AutopharmaApp extends ConsumerWidget {
  const AutopharmaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp.router(
      title: 'Pharmaxy',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      routerConfig: appRouter,
      debugShowCheckedModeBanner: false,
    );
  }
}
