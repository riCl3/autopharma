/// Centralized app constants (route names, table names, limits).
class AppConstants {
  AppConstants._();

  // Routes
  static const String dashboard = '/';
  static const String medicines = '/medicines';
  static const String medicineForm = '/medicines/new';
  static String medicineEdit(String id) => '/medicines/$id/edit';
  static const String inventory = '/inventory';
  static const String inventoryForm = '/inventory/form';
  static const String customers = '/customers';
  static const String customersForm = '/customers/form';
  static const String sales = '/sales';
  static const String saleHistory = '/sales/history';
  static const String saleDetail = '/sales/detail';
  static const String settings = '/settings';

  // Pagination
  static const int pageSize = 20;

  // Stock thresholds
  static const int defaultLowStockThreshold = 10;

  // Currency
  static const String defaultCurrency = 'INR';

  // Billing discount guard (plan A3 interim; settings UI arrives later).
  static const int maxDiscountPercent = 15;
  static const String managerOverrideCode = '1234';
}
