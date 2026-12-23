import 'package:go_router/go_router.dart';

import 'package:autopharma/app/shell/app_shell.dart';
import 'package:autopharma/features/branches/ui/branches_page.dart';
import 'package:autopharma/features/customers/ui/customer_form_screen.dart';
import 'package:autopharma/features/customers/ui/customer_list_screen.dart';
import 'package:autopharma/features/customers/ui/customer_profile_screen.dart';
import 'package:autopharma/features/dashboard/ui/dashboard_page.dart';
import 'package:autopharma/features/employees/ui/employees_page.dart';
import 'package:autopharma/features/expiry/ui/expiry_page.dart';
import 'package:autopharma/features/inventory/ui/inventory_page.dart';
import 'package:autopharma/features/inventory/ui/stock_count_screen.dart';
import 'package:autopharma/features/inventory/ui/medicine_form_screen.dart';
import 'package:autopharma/features/inventory/ui/medicine_list_screen.dart';
import 'package:autopharma/features/notifications/ui/notifications_page.dart';
import 'package:autopharma/features/prescriptions/ui/prescriptions_page.dart';
import 'package:autopharma/features/purchases/ui/purchase_detail_screen.dart';
import 'package:autopharma/features/purchases/ui/purchase_entry_screen.dart';
import 'package:autopharma/features/purchases/ui/purchases_page.dart';
import 'package:autopharma/features/reports/ui/reports_page.dart';
import 'package:autopharma/features/sales/ui/pos_screen.dart';
import 'package:autopharma/features/sales/ui/sale_detail_screen.dart';
import 'package:autopharma/features/sales/ui/sale_history_screen.dart';
import 'package:autopharma/features/settings/ui/settings_page.dart';
import 'package:autopharma/features/suppliers/ui/supplier_form_screen.dart';
import 'package:autopharma/features/suppliers/ui/supplier_list_screen.dart';
import 'package:autopharma/features/suppliers/ui/supplier_profile_screen.dart';

/// GoRouter configuration. All navigation lives here; every `context.push`
/// target used by a screen must be declared below (plan F5).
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
          builder: (context, state) => const MedicineListScreen(),
          routes: [
            GoRoute(
              path: 'new',
              builder: (context, state) => const MedicineFormScreen(),
            ),
            GoRoute(
              path: ':id/edit',
              builder: (context, state) =>
                  MedicineFormScreen(medicineId: state.pathParameters['id']),
            ),
          ],
        ),
        GoRoute(
          path: '/inventory',
          builder: (context, state) => const InventoryPage(),
          routes: [
            GoRoute(
              path: 'count',
              builder: (context, state) => const StockCountScreen(),
            ),
          ],
        ),
        GoRoute(
          path: '/customers',
          builder: (context, state) => const CustomerListScreen(),
          routes: [
            GoRoute(
              path: 'form',
              builder: (context, state) => const CustomerFormScreen(),
            ),
            GoRoute(
              path: 'form/:id',
              builder: (context, state) =>
                  CustomerFormScreen(customerId: state.pathParameters['id']),
            ),
            GoRoute(
              path: ':id',
              builder: (context, state) => CustomerProfileScreen(
                customerId: state.pathParameters['id']!,
              ),
            ),
          ],
        ),
        GoRoute(
          path: '/prescriptions',
          builder: (context, state) => const PrescriptionsPage(),
        ),
        GoRoute(
          path: '/expiry',
          builder: (context, state) => const ExpiryPage(),
        ),
        GoRoute(
          path: '/purchases',
          builder: (context, state) => const PurchasesPage(),
          routes: [
            GoRoute(
              path: 'new',
              builder: (context, state) => PurchaseEntryScreen(
                purchaseOrderId: state.uri.queryParameters['poId'],
              ),
            ),
            GoRoute(
              path: ':id',
              builder: (context, state) => PurchaseDetailScreen(
                purchaseId: state.pathParameters['id']!,
              ),
            ),
          ],
        ),
        GoRoute(
          path: '/suppliers',
          builder: (context, state) => const SupplierListScreen(),
          routes: [
            GoRoute(
              path: 'new',
              builder: (context, state) => const SupplierFormScreen(),
            ),
            GoRoute(
              path: ':id',
              builder: (context, state) => SupplierProfileScreen(
                supplierId: state.pathParameters['id']!,
              ),
              routes: [
                GoRoute(
                  path: 'edit',
                  builder: (context, state) => SupplierFormScreen(
                    supplierId: state.pathParameters['id'],
                  ),
                ),
              ],
            ),
          ],
        ),
        // Real POS screen (was hidden behind a placeholder page).
        GoRoute(path: '/pos', builder: (context, state) => const PosScreen()),
        GoRoute(
          path: '/sales',
          builder: (context, state) => const SaleHistoryScreen(),
          routes: [
            // Alias kept for the path POS checkout historically pushed.
            GoRoute(
              path: 'history',
              builder: (context, state) => const SaleHistoryScreen(),
            ),
            GoRoute(
              path: 'detail/:id',
              builder: (context, state) =>
                  SaleDetailScreen(saleId: state.pathParameters['id']!),
            ),
          ],
        ),
        GoRoute(
          path: '/reports',
          builder: (context, state) => const ReportsPage(),
        ),
        GoRoute(
          path: '/branches',
          builder: (context, state) => const BranchesPage(),
        ),
        GoRoute(
          path: '/employees',
          builder: (context, state) => const EmployeesPage(),
        ),
        GoRoute(
          path: '/notifications',
          builder: (context, state) => const NotificationsPage(),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsPage(),
        ),
      ],
    ),
  ],
);
