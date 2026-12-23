import 'package:material_ui/material_ui.dart';

/// A single sidebar/bottom-navigation entry.
class AppNavItem {
  const AppNavItem({
    required this.path,
    required this.label,
    required this.icon,
    required this.group,
  });

  final String path;
  final String label;
  final IconData icon;

  /// Sidebar section heading this item belongs to (plan F5 grouping).
  final String group;
}

/// Navigation model for the shell. The sidebar (desktop, grouped) and
/// bottom navigation (mobile, flat scrollable) are both driven by this
/// single list.
const List<AppNavItem> appNavItems = [
  AppNavItem(
    path: '/',
    label: 'Dashboard',
    icon: Icons.dashboard_outlined,
    group: 'Overview',
  ),
  AppNavItem(
    path: '/notifications',
    label: 'Store Alerts',
    icon: Icons.notifications_outlined,
    group: 'Overview',
  ),
  AppNavItem(
    path: '/medicines',
    label: 'Medicines',
    icon: Icons.medication_outlined,
    group: 'Operations',
  ),
  AppNavItem(
    path: '/inventory',
    label: 'Inventory',
    icon: Icons.inventory_2_outlined,
    group: 'Operations',
  ),
  AppNavItem(
    path: '/customers',
    label: 'Customers',
    icon: Icons.people_outline,
    group: 'Operations',
  ),
  AppNavItem(
    path: '/prescriptions',
    label: 'Prescriptions',
    icon: Icons.receipt_long_outlined,
    group: 'Operations',
  ),
  AppNavItem(
    path: '/expiry',
    label: 'Expiry',
    icon: Icons.event_busy_outlined,
    group: 'Operations',
  ),
  AppNavItem(
    path: '/pos',
    label: 'POS Billing',
    icon: Icons.point_of_sale,
    group: 'Transactions',
  ),
  AppNavItem(
    path: '/sales',
    label: 'Sales History',
    icon: Icons.receipt_long,
    group: 'Transactions',
  ),
  AppNavItem(
    path: '/purchases',
    label: 'Purchases',
    icon: Icons.shopping_cart_outlined,
    group: 'Transactions',
  ),
  AppNavItem(
    path: '/suppliers',
    label: 'Suppliers',
    icon: Icons.business_outlined,
    group: 'Transactions',
  ),
  AppNavItem(
    path: '/reports',
    label: 'Analytics',
    icon: Icons.bar_chart_outlined,
    group: 'Insights',
  ),
  AppNavItem(
    path: '/branches',
    label: 'Branches',
    icon: Icons.store_mall_directory_outlined,
    group: 'General',
  ),
  AppNavItem(
    path: '/employees',
    label: 'Team & Access',
    icon: Icons.badge_outlined,
    group: 'General',
  ),
  AppNavItem(
    path: '/settings',
    label: 'Settings',
    icon: Icons.settings_outlined,
    group: 'General',
  ),
];
