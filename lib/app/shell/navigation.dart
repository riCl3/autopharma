import 'package:flutter/material.dart';

/// A single sidebar/bottom-navigation entry.
class AppNavItem {
  const AppNavItem({
    required this.path,
    required this.label,
    required this.icon,
  });

  final String path;
  final String label;
  final IconData icon;
}

/// Navigation model for the shell. The sidebar (desktop) and bottom
/// navigation (mobile) are both driven by this single list.
const List<AppNavItem> appNavItems = [
  AppNavItem(path: '/', label: 'Dashboard', icon: Icons.dashboard_outlined),
  AppNavItem(
    path: '/medicines',
    label: 'Medicines',
    icon: Icons.medication_outlined,
  ),
  AppNavItem(
    path: '/inventory',
    label: 'Inventory',
    icon: Icons.inventory_2_outlined,
  ),
  AppNavItem(
    path: '/purchases',
    label: 'Purchases',
    icon: Icons.shopping_cart_outlined,
  ),
  AppNavItem(
    path: '/suppliers',
    label: 'Suppliers',
    icon: Icons.business_outlined,
  ),
  AppNavItem(path: '/pos', label: 'POS Billing', icon: Icons.point_of_sale),
  AppNavItem(path: '/sales', label: 'Sales History', icon: Icons.receipt_long),
  AppNavItem(
    path: '/reports',
    label: 'Analytics',
    icon: Icons.bar_chart_outlined,
  ),
  AppNavItem(
    path: '/settings',
    label: 'Settings',
    icon: Icons.settings_outlined,
  ),
];
