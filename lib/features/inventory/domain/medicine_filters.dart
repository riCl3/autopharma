import 'package:autopharma/core/database/app_database.dart';

/// Status filter for the medicine master list.
enum MedicineStatusFilter {
  all('All'),
  active('Active'),
  inactive('Inactive'),
  lowStock('Low stock');

  const MedicineStatusFilter(this.label);

  final String label;
}

/// Case-insensitive search across the fields staff actually type: name, brand,
/// generic name, code and barcode.
bool medicineMatchesQuery(Medicine medicine, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return true;
  final haystack = [
    medicine.name,
    medicine.brandName ?? '',
    medicine.genericName ?? '',
    medicine.sku ?? '',
    medicine.barcode ?? '',
  ].join(' ').toLowerCase();
  return haystack.contains(needle);
}

/// Applies the toolbar filters. Pure so it can be unit tested without widgets.
List<Medicine> filterMedicines(
  List<Medicine> medicines, {
  String query = '',
  String? category,
  MedicineStatusFilter status = MedicineStatusFilter.all,
}) {
  return medicines.where((medicine) {
    if (!medicineMatchesQuery(medicine, query)) return false;
    if (category != null && category.isNotEmpty) {
      if ((medicine.category ?? '') != category) return false;
    }
    switch (status) {
      case MedicineStatusFilter.all:
        break;
      case MedicineStatusFilter.active:
        if (!medicine.isActive) return false;
        break;
      case MedicineStatusFilter.inactive:
        if (medicine.isActive) return false;
        break;
      case MedicineStatusFilter.lowStock:
        if (medicine.stock > medicine.minStockLevel) return false;
        break;
    }
    return true;
  }).toList();
}

/// Distinct, sorted categories present in [medicines].
List<String> medicineCategories(List<Medicine> medicines) {
  final categories = <String>{
    for (final medicine in medicines)
      if (medicine.category != null && medicine.category!.trim().isNotEmpty)
        medicine.category!.trim(),
  };
  return categories.toList()..sort();
}
