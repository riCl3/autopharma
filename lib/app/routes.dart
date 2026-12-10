import 'package:go_router/go_router.dart';

import 'package:autopharma/app/shell/app_shell.dart';
import 'package:autopharma/features/dashboard/ui/dashboard_page.dart';
import 'package:autopharma/features/medicines/ui/medicines_page.dart';
import 'package:autopharma/features/inventory/ui/inventory_page.dart';
import 'package:autopharma/features/purchases/ui/purchases_page.dart';
import 'package:autopharma/features/suppliers/ui/suppliers_page.dart';
import 'package:autopharma/features/pos/ui/pos_page.dart';
import 'package:autopharma/features/sales/ui/sales_history_page.dart';
import 'package:autopharma/features/reports/ui/reports_page.dart';
import 'package:autopharma/features/settings/ui/settings_page.dart';

/// GoRouter configuration. All navigation lives here; screens never navigate
/// directly — they expose callbacks handled by the notifier or shell.
final GoRouter appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    ShellRoute(
      builder: (context, state, child) =>
          AppShell(location: state.matchedLocation, child: child),
      routes: [
        GoRoute(path: '/', builder: (context, state) => const DashboardPage()),
        GoRoute(
          path: '/medicines',
          builder: (context, state) => const MedicinesPage(),
        ),
        GoRoute(
          path: '/inventory',
          builder: (context, state) => const InventoryPage(),
        ),
        GoRoute(
          path: '/purchases',
          builder: (context, state) => const PurchasesPage(),
        ),
        GoRoute(
          path: '/suppliers',
          builder: (context, state) => const SuppliersPage(),
        ),
        GoRoute(path: '/pos', builder: (context, state) => const PosPage()),
        GoRoute(
          path: '/sales',
          builder: (context, state) => const SalesHistoryPage(),
        ),
        GoRoute(
          path: '/reports',
          builder: (context, state) => const ReportsPage(),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsPage(),
        ),
      ],
    ),
  ],
);
