import 'package:flutter/material.dart';
import 'package:autopharma/app/routes.dart';
import 'package:autopharma/app/theme/app_theme.dart';

/// Root application widget. Wires GoRouter and the centralized light theme.
class AutopharmaApp extends StatelessWidget {
  const AutopharmaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Pharmaxy',
      theme: AppTheme.light(),
      routerConfig: appRouter,
      debugShowCheckedModeBanner: false,
    );
  }
}
