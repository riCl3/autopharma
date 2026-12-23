import 'package:drift/drift.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/gst_utils.dart';

/// Supported invoice layout formats.
abstract final class InvoiceFormats {
  static const String a4 = 'a4';
  static const String thermal80 = 'thermal80';
  static const String thermal58 = 'thermal58';

  static const List<String> all = [a4, thermal80, thermal58];

  static String label(String format) => switch (format) {
    a4 => 'A4 Tax Invoice',
    thermal80 => 'Thermal 80mm',
    thermal58 => 'Thermal 58mm',
    _ => format,
  };

  static double? thermalWidthMm(String format) => switch (format) {
    thermal80 => 80,
    thermal58 => 58,
    _ => null,
  };
}

/// Supported barcode scanner input modes.
abstract final class ScannerModes {
  static const String camera = 'camera';
  static const String keyboardWedge = 'keyboard_wedge';

  static const List<String> all = [camera, keyboardWedge];

  static String label(String mode) => switch (mode) {
    camera => 'Camera / Manual dialog',
    keyboardWedge => 'USB / Keyboard wedge scanner',
    _ => mode,
  };
}

/// Supported app languages (stored for locale/receipt preferences).
abstract final class AppLanguages {
  static const Map<String, String> labels = {
    'en': 'English',
    'hi': 'Hindi (हिन्दी)',
  };
}

/// Contract for store configuration & numbering sequence management.
abstract class SettingsRepository {
  Future<StoreSetting> getSettings();
  Future<StoreSetting> saveSettings(StoreSetting settings);
  Future<void> recordBackupStatus({
    required String status,
    String? backupPath,
    String? error,
  });
}

/// Drift-backed implementation using the single `'default'` row in [StoreSettings].
class SettingsRepositoryImpl implements SettingsRepository {
  SettingsRepositoryImpl(this._db);

  final AppDatabase _db;
  static const String defaultId = 'default';

  @override
  Future<StoreSetting> getSettings() async {
    final existing = await (_db.select(
      _db.storeSettings,
    )..where((s) => s.id.equals(defaultId))).getSingleOrNull();
    if (existing != null) return existing;

    await _db
        .into(_db.storeSettings)
        .insert(StoreSettingsCompanion.insert(id: const Value(defaultId)));
    return (_db.select(
      _db.storeSettings,
    )..where((s) => s.id.equals(defaultId))).getSingle();
  }

  void _validate(StoreSetting s) {
    if (s.storeName.trim().isEmpty) {
      throw ValidationException('Store name is required');
    }
    final gstin = s.gstin.trim().toUpperCase();
    if (gstin.isNotEmpty &&
        !RegExp(
          r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$',
        ).hasMatch(gstin)) {
      throw ValidationException(
        'Enter a valid 15-character GSTIN, or leave it blank',
      );
    }
    final email = s.email?.trim() ?? '';
    if (email.isNotEmpty && !email.contains('@')) {
      throw ValidationException('Enter a valid email address');
    }
    if (!GstUtils.isAllowedRate(s.defaultGstRate)) {
      throw ValidationException('Select a valid default GST rate');
    }
    if (s.maxDiscountPercent < 0 || s.maxDiscountPercent > 100) {
      throw ValidationException('Max discount % must be between 0 and 100');
    }
    if (s.managerOverrideCode.trim().isEmpty) {
      throw ValidationException('Manager override code is required');
    }
    for (final prefix in [
      s.salePrefix,
      s.purchasePrefix,
      s.saleReturnPrefix,
      s.purchaseReturnPrefix,
      s.purchaseOrderPrefix,
      s.prescriptionPrefix,
    ]) {
      if (prefix.trim().isEmpty) {
        throw ValidationException('Document prefixes cannot be empty');
      }
    }
    if (s.autoBackupIntervalHours < 1) {
      throw ValidationException('Auto-backup interval must be at least 1 hour');
    }
  }

  @override
  Future<StoreSetting> saveSettings(StoreSetting settings) async {
    _validate(settings);
    await getSettings();
    final cleaned = settings.copyWith(
      id: defaultId,
      storeName: settings.storeName.trim(),
      address: settings.address.trim(),
      phone: settings.phone.trim(),
      email: Value(
        settings.email == null || settings.email!.trim().isEmpty
            ? null
            : settings.email!.trim(),
      ),
      gstin: settings.gstin.trim().toUpperCase(),
      salePrefix: settings.salePrefix.trim().toUpperCase(),
      purchasePrefix: settings.purchasePrefix.trim().toUpperCase(),
      saleReturnPrefix: settings.saleReturnPrefix.trim().toUpperCase(),
      purchaseReturnPrefix: settings.purchaseReturnPrefix.trim().toUpperCase(),
      purchaseOrderPrefix: settings.purchaseOrderPrefix.trim().toUpperCase(),
      prescriptionPrefix: settings.prescriptionPrefix.trim().toUpperCase(),
      managerOverrideCode: settings.managerOverrideCode.trim(),
      updatedAt: DateTime.now(),
    );
    await _db.update(_db.storeSettings).replace(cleaned);
    CurrencyUtils.configure(cleaned.currencyCode);
    return cleaned;
  }

  @override
  Future<void> recordBackupStatus({
    required String status,
    String? backupPath,
    String? error,
  }) async {
    await getSettings();
    await (_db.update(
      _db.storeSettings,
    )..where((s) => s.id.equals(defaultId))).write(
      StoreSettingsCompanion(
        lastBackupAt: status == 'ok'
            ? Value(DateTime.now())
            : const Value.absent(),
        lastBackupPath: backupPath != null
            ? Value(backupPath)
            : const Value.absent(),
        lastBackupStatus: Value(status),
        lastBackupError: Value(error),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }
}
