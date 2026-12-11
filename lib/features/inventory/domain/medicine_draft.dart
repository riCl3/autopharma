import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/inventory/domain/barcode_utils.dart';

/// Editable snapshot of a medicine. Kept separate from the drift row so the UI
/// can validate before anything touches SQLite.
class MedicineDraft {
  const MedicineDraft({
    this.id = '',
    required this.name,
    this.sku,
    this.brandName,
    this.genericName,
    this.manufacturer,
    this.strength,
    this.dosageForm,
    this.packSize,
    this.saleUnit,
    this.hsnCode,
    this.gstRate = 12,
    this.barcode,
    this.prescriptionRequired = false,
    this.sellPriceCents = 0,
    this.purchasePriceCents,
    this.mrpCents,
    this.minStockLevel = 10,
    this.rackLocation,
    this.category,
    this.isActive = true,
    this.openingStock = 0,
  });

  final String id;
  final String name;
  final String? sku;
  final String? brandName;
  final String? genericName;
  final String? manufacturer;
  final String? strength;
  final String? dosageForm;
  final String? packSize;
  final String? saleUnit;
  final String? hsnCode;
  final int gstRate;
  final String? barcode;
  final bool prescriptionRequired;
  final int sellPriceCents;
  final int? purchasePriceCents;
  final int? mrpCents;
  final int minStockLevel;
  final String? rackLocation;
  final String? category;
  final bool isActive;

  /// Optional opening quantity for a brand-new medicine. Creates one opening
  /// batch so batch-level stock and selling work from day one.
  final int openingStock;

  bool get isNew => id.isEmpty;

  String? get normalizedBarcode => BarcodeUtils.normalize(barcode);

  Medicine toMedicine({
    required String id,
    required int stock,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) {
    return Medicine(
      id: id,
      name: name.trim(),
      sellPriceCents: sellPriceCents,
      stock: stock,
      createdAt: createdAt,
      updatedAt: updatedAt,
      sku: _clean(sku),
      brandName: _clean(brandName),
      genericName: _clean(genericName),
      manufacturer: _clean(manufacturer),
      strength: _clean(strength),
      dosageForm: _clean(dosageForm),
      packSize: _clean(packSize),
      saleUnit: _clean(saleUnit),
      hsnCode: _clean(hsnCode),
      gstRate: gstRate,
      barcode: normalizedBarcode,
      prescriptionRequired: prescriptionRequired,
      purchasePriceCents: purchasePriceCents,
      mrpCents: mrpCents,
      minStockLevel: minStockLevel,
      rackLocation: _clean(rackLocation),
      category: _clean(category),
      isActive: isActive,
    );
  }

  MedicineDraft copyWith({String? id, bool? isActive}) => MedicineDraft(
    id: id ?? this.id,
    name: name,
    sku: sku,
    brandName: brandName,
    genericName: genericName,
    manufacturer: manufacturer,
    strength: strength,
    dosageForm: dosageForm,
    packSize: packSize,
    saleUnit: saleUnit,
    hsnCode: hsnCode,
    gstRate: gstRate,
    barcode: barcode,
    prescriptionRequired: prescriptionRequired,
    sellPriceCents: sellPriceCents,
    purchasePriceCents: purchasePriceCents,
    mrpCents: mrpCents,
    minStockLevel: minStockLevel,
    rackLocation: rackLocation,
    category: category,
    isActive: isActive ?? this.isActive,
    openingStock: openingStock,
  );

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  /// Valid GST slabs for medicines in India.
  static const List<int> gstRates = [0, 5, 12, 18];

  static const List<String> dosageForms = [
    'Tablet',
    'Capsule',
    'Syrup',
    'Suspension',
    'Injection',
    'Ointment',
    'Cream',
    'Drops',
    'Inhaler',
    'Powder',
    'Gel',
    'Other',
  ];

  static const List<String> saleUnits = [
    'Strip',
    'Tablet',
    'Capsule',
    'Bottle',
    'Vial',
    'Ampoule',
    'Tube',
    'Sachet',
    'Box',
    'Piece',
  ];

  static const List<String> categorySuggestions = [
    'Analgesic',
    'Antibiotic',
    'Antacid',
    'Antidiabetic',
    'Antihistamine',
    'Antiseptic',
    'Cardiovascular',
    'Dermatology',
    'Vitamin',
    'Respiratory',
  ];
}

/// Pure validation for a [MedicineDraft]. Throws [ValidationException] with a
/// user-facing message for the first problem found.
void validateMedicineDraft(MedicineDraft draft) {
  if (draft.name.trim().isEmpty) {
    throw ValidationException('Medicine name is required');
  }
  if (!MedicineDraft.gstRates.contains(draft.gstRate)) {
    throw ValidationException('GST rate must be one of 0, 5, 12 or 18%');
  }
  if (draft.sellPriceCents < 0 ||
      (draft.purchasePriceCents != null && draft.purchasePriceCents! < 0) ||
      (draft.mrpCents != null && draft.mrpCents! < 0)) {
    throw ValidationException('Prices cannot be negative');
  }
  if (draft.mrpCents != null && draft.mrpCents! < draft.sellPriceCents) {
    throw ValidationException('MRP cannot be lower than the selling price');
  }
  if (draft.minStockLevel < 0) {
    throw ValidationException('Minimum stock level cannot be negative');
  }
  if (draft.openingStock < 0) {
    throw ValidationException('Opening stock cannot be negative');
  }

  final barcode = draft.normalizedBarcode;
  if (barcode != null && !BarcodeUtils.isValidFormat(barcode)) {
    throw ValidationException(
      'Barcode must be 4–32 letters, digits, dots, dashes or underscores',
    );
  }

  final hsn = draft.hsnCode?.trim();
  if (hsn != null && hsn.isNotEmpty && !RegExp(r'^\d{4,8}$').hasMatch(hsn)) {
    throw ValidationException('HSN code must be 4–8 digits');
  }
}
