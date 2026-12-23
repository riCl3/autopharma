import 'package:drift/drift.dart';

/// Single-row store configuration, tax/invoice preferences, hardware
/// settings, and automatic backup tracking. Row ID is always `'default'`.
class StoreSettings extends Table {
  TextColumn get id => text().withDefault(const Constant('default'))();

  // Store identity
  TextColumn get storeName =>
      text().withDefault(const Constant('Pharmaxy Pharmacy'))();
  TextColumn get address =>
      text().withDefault(const Constant('123 Main Road, India'))();
  TextColumn get phone => text().withDefault(const Constant('9876500000'))();
  TextColumn get email => text().nullable()();
  TextColumn get gstin =>
      text().withDefault(const Constant('29ABCDE1234F1Z5'))();
  TextColumn get logoPath => text().nullable()();

  // Tax & invoice settings
  BoolColumn get gstEnabled => boolean().withDefault(const Constant(true))();
  IntColumn get defaultGstRate => integer().withDefault(const Constant(12))();
  /// a4 | thermal80 | thermal58
  TextColumn get invoiceFormat =>
      text().withDefault(const Constant('a4'))();
  TextColumn get invoiceFooter => text().withDefault(
    const Constant('Thank you. Please retain this invoice for returns.'),
  )();

  // Document numbering prefixes
  TextColumn get salePrefix => text().withDefault(const Constant('INV'))();
  TextColumn get purchasePrefix => text().withDefault(const Constant('PUR'))();
  TextColumn get saleReturnPrefix =>
      text().withDefault(const Constant('SR'))();
  TextColumn get purchaseReturnPrefix =>
      text().withDefault(const Constant('PR'))();
  TextColumn get purchaseOrderPrefix =>
      text().withDefault(const Constant('PO'))();
  TextColumn get prescriptionPrefix =>
      text().withDefault(const Constant('RX'))();

  // Billing / POS rules & hardware
  IntColumn get maxDiscountPercent =>
      integer().withDefault(const Constant(15))();
  TextColumn get managerOverrideCode =>
      text().withDefault(const Constant('1234'))();
  BoolColumn get autoPrintReceipt =>
      boolean().withDefault(const Constant(false))();
  TextColumn get printerName => text().nullable()();
  /// camera | keyboard_wedge
  TextColumn get scannerMode =>
      text().withDefault(const Constant('camera'))();

  // Locale
  TextColumn get currencyCode => text().withDefault(const Constant('INR'))();
  TextColumn get languageCode => text().withDefault(const Constant('en'))();

  // Data safety, alerts & login security (§12 & §13)
  BoolColumn get requireLogin =>
      boolean().withDefault(const Constant(false))();
  IntColumn get expiryAlertDays =>
      integer().withDefault(const Constant(30))();
  TextColumn get subscriptionPlanName =>
      text().withDefault(const Constant('Standard'))();
  DateTimeColumn get subscriptionExpiresAt => dateTime().nullable()();
  IntColumn get subscriptionReminderDays =>
      integer().withDefault(const Constant(14))();
  BoolColumn get autoBackupEnabled =>
      boolean().withDefault(const Constant(true))();
  IntColumn get autoBackupIntervalHours =>
      integer().withDefault(const Constant(24))();
  DateTimeColumn get lastBackupAt => dateTime().nullable()();
  TextColumn get lastBackupPath => text().nullable()();
  /// ok | failed | null
  TextColumn get lastBackupStatus => text().nullable()();
  TextColumn get lastBackupError => text().nullable()();

  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
