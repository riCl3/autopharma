import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:autopharma/core/data/backup_service.dart';
import 'package:autopharma/core/data/document_number_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';
import 'package:autopharma/features/sales/invoice_pdf.dart';
import 'package:autopharma/features/settings/data/settings_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SettingsRepositoryImpl settingsRepo;

  setUp(() async {
    db = AppDatabase.custom(NativeDatabase.memory());
    settingsRepo = SettingsRepositoryImpl(db);
    CurrencyUtils.configure('INR');
  });

  tearDown(() async {
    CurrencyUtils.configure('INR');
    await db.close();
  });

  group('store settings', () {
    test('creates default settings and persists valid updates', () async {
      final defaults = await settingsRepo.getSettings();
      expect(defaults.id, 'default');
      expect(defaults.storeName, 'Pharmaxy Pharmacy');
      expect(defaults.salePrefix, 'INV');

      final saved = await settingsRepo.saveSettings(
        defaults.copyWith(
          storeName: 'HealthFirst Chemists',
          gstin: '27aaecm1234f1z5',
          salePrefix: 'rx',
          maxDiscountPercent: 25,
          currencyCode: 'USD',
        ),
      );
      expect(saved.storeName, 'HealthFirst Chemists');
      expect(saved.gstin, '27AAECM1234F1Z5');
      expect(saved.salePrefix, 'RX');
      expect(saved.maxDiscountPercent, 25);
      expect(CurrencyUtils.format(1250), contains(r'$'));
    });

    test('validation rejects invalid GSTIN, blank store name and bad discount', () async {
      final s = await settingsRepo.getSettings();
      await expectLater(
        () => settingsRepo.saveSettings(s.copyWith(storeName: '  ')),
        throwsA(isA<ValidationException>()),
      );
      await expectLater(
        () => settingsRepo.saveSettings(s.copyWith(gstin: 'BAD')),
        throwsA(isA<ValidationException>()),
      );
      await expectLater(
        () => settingsRepo.saveSettings(s.copyWith(maxDiscountPercent: 120)),
        throwsA(isA<ValidationException>()),
      );
      await expectLater(
        () => settingsRepo.saveSettings(s.copyWith(salePrefix: '  ')),
        throwsA(isA<ValidationException>()),
      );
    });

    test('document numbering and sale discount cap respect settings', () async {
      await seedInventoryIfEmpty(db);
      final s = await settingsRepo.getSettings();
      await settingsRepo.saveSettings(
        s.copyWith(salePrefix: 'BILL', maxDiscountPercent: 25),
      );

      final docs = DocumentNumberService(db);
      final firstNo = await docs.nextDocumentNumber(
        docType: DocTypes.sale,
        date: DateTime(2026, 6, 1),
      );
      expect(firstNo, 'BILL/2026-27/0001');

      await docs.setLastIssuedNumber(
        docType: DocTypes.sale,
        financialYear: '2026-27',
        lastIssuedNumber: 99,
        prefix: 'BILL',
      );
      final nextNo = await docs.nextDocumentNumber(
        docType: DocTypes.sale,
        date: DateTime(2026, 6, 2),
      );
      expect(nextNo, 'BILL/2026-27/0100');

      final sales = SaleRepositoryImpl(db);
      // 20% discount is allowed now because maxDiscountPercent was raised to 25%.
      final sale = await sales.createSale(
        CheckoutInput(
          items: const [
            SaleCheckoutItem(medicineId: 'med-paracetamol', quantity: 1),
          ],
          cartDiscountPercent: 20,
          date: DateTime(2026, 6, 3),
        ),
      );
      expect(sale.invoiceNo, 'BILL/2026-27/0101');
      expect(sale.totalCents, 400);

      final pdf = await buildInvoicePdf(
        sale: sale,
        items: await sales.getItems(sale.id),
        settings: await settingsRepo.getSettings(),
      );
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    });
  });

  group('backup & restore', () {
    test('creates db & json backups, validates, and restores state', () async {
      final tempDir = await Directory.systemTemp.createTemp('autopharma_bak_');
      addTearDown(() => tempDir.delete(recursive: true));

      final dbDir = Directory(p.join(tempDir.path, 'db'));
      final backupDir = Directory(p.join(tempDir.path, 'backups'));
      await dbDir.create(recursive: true);

      const service = BackupService();
      final dbFile = await service.databaseFile(overrideDir: dbDir);
      var fileDb = AppDatabase.custom(NativeDatabase(dbFile));
      await seedInventoryIfEmpty(fileDb);
      await SettingsRepositoryImpl(fileDb).saveSettings(
        (await SettingsRepositoryImpl(fileDb).getSettings()).copyWith(
          storeName: 'Snapshot Store',
        ),
      );

      final snapshot = await service.createBackup(
        fileDb,
        overrideDir: backupDir,
      );
      expect(await snapshot.exists(), isTrue);

      final jsonExport = await service.exportJsonBackup(
        fileDb,
        overrideDir: backupDir,
      );
      expect(await jsonExport.exists(), isTrue);
      final decoded =
          jsonDecode(await jsonExport.readAsString()) as Map<String, Object?>;
      expect(decoded['tables'], isA<Map>());

      final listed = await service.listBackups(overrideDir: backupDir);
      expect(listed, hasLength(2));

      // Mutate live DB after backup.
      await SettingsRepositoryImpl(fileDb).saveSettings(
        (await SettingsRepositoryImpl(fileDb).getSettings()).copyWith(
          storeName: 'Modified Store',
        ),
      );
      expect(
        (await SettingsRepositoryImpl(fileDb).getSettings()).storeName,
        'Modified Store',
      );

      // Invalid file is rejected.
      final badFile = File(p.join(tempDir.path, 'bad.db'))
        ..writeAsStringSync('not sqlite');
      await expectLater(
        () => service.validateBackupDatabase(badFile.path),
        throwsA(isA<ValidationException>()),
      );

      // Restore from earlier snapshot.
      final safety = await service.restoreFromBackup(
        backupPath: snapshot.path,
        currentDb: fileDb,
        overrideDbDir: dbDir,
        overrideBackupDir: backupDir,
      );
      expect(safety, isNotNull);

      fileDb = AppDatabase.custom(NativeDatabase(dbFile));
      addTearDown(fileDb.close);
      final restoredSettings =
          await SettingsRepositoryImpl(fileDb).getSettings();
      expect(restoredSettings.storeName, 'Snapshot Store');
    });
  });
}
