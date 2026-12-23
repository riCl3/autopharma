import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/data/backup_service.dart';
import 'package:autopharma/core/data/document_number_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/features/employees/data/activity_logger.dart';
import 'package:autopharma/features/employees/domain/auth_notifier.dart';
import 'package:autopharma/features/settings/data/settings_repository.dart';

/// Holds store settings, syncs currency formatting, and coordinates
/// manual/automatic backups and database restore.
class SettingsNotifier extends AsyncNotifier<StoreSetting> {
  SettingsRepository get _repo => ref.read(settingsRepositoryProvider);
  AppDatabase get _db => ref.read(appDatabaseProvider);
  static const _backupService = BackupService();

  @override
  Future<StoreSetting> build() async {
    final settings = await _repo.getSettings();
    CurrencyUtils.configure(settings.currencyCode);
    return settings;
  }

  Future<StoreSetting> save(StoreSetting updated) async {
    final saved = await _repo.saveSettings(updated);
    final actor = ref.read(authNotifierProvider).asData?.value.currentUser;
    await ActivityLogger.record(
      _db,
      actor: actor,
      action: 'settings.updated',
      entityType: 'settings',
      entityId: saved.id,
      summary: 'Updated store & security settings',
    );
    state = AsyncValue.data(saved);
    return saved;
  }

  /// Creates a manual SQLite `.db` backup and updates last-backup metadata.
  Future<File> createManualBackup({Directory? overrideDir}) async {
    try {
      final file = await _backupService.createBackup(
        _db,
        overrideDir: overrideDir,
      );
      await _repo.recordBackupStatus(status: 'ok', backupPath: file.path);
      ref.invalidateSelf();
      return file;
    } catch (e) {
      await _repo.recordBackupStatus(status: 'failed', error: e.toString());
      ref.invalidateSelf();
      rethrow;
    }
  }

  /// Exports all tables to a portable JSON file in the backups folder.
  Future<File> exportJson({Directory? overrideDir}) {
    return _backupService.exportJsonBackup(_db, overrideDir: overrideDir);
  }

  /// Runs an automatic backup when enabled and past the configured interval.
  /// Safe to call on app startup; failures are recorded without throwing.
  Future<void> runAutoBackupIfDue({Directory? overrideDir}) async {
    if (overrideDir == null && Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      final settings = await _repo.getSettings();
      if (!settings.autoBackupEnabled) return;
      final last = settings.lastBackupAt;
      if (last != null) {
        final elapsedHours = DateTime.now().difference(last).inHours;
        if (elapsedHours < settings.autoBackupIntervalHours) return;
      }
      final file = await _backupService.createBackup(
        _db,
        overrideDir: overrideDir,
        prefix: 'auto_backup',
      );
      await _repo.recordBackupStatus(status: 'ok', backupPath: file.path);
      ref.invalidateSelf();
    } catch (e) {
      try {
        await _repo.recordBackupStatus(status: 'failed', error: e.toString());
        ref.invalidateSelf();
      } catch (_) {}
    }
  }

  /// Validates and restores `autopharma.db` from [backupPath], then
  /// invalidates `appDatabaseProvider` so every repository reconnects cleanly.
  Future<void> restoreBackup(
    String backupPath, {
    Directory? overrideDbDir,
    Directory? overrideBackupDir,
  }) async {
    await _backupService.restoreFromBackup(
      backupPath: backupPath,
      currentDb: _db,
      overrideDbDir: overrideDbDir,
      overrideBackupDir: overrideBackupDir,
    );
    ref.invalidate(appDatabaseProvider);
    ref.invalidateSelf();
  }

  Future<List<DocumentSequence>> getDocumentSequences() =>
      DocumentNumberService(_db).getSequences();

  Future<void> setSequenceLastIssued({
    required String docType,
    required String financialYear,
    required int lastIssuedNumber,
    required String prefix,
  }) async {
    await DocumentNumberService(_db).setLastIssuedNumber(
      docType: docType,
      financialYear: financialYear,
      lastIssuedNumber: lastIssuedNumber,
      prefix: prefix,
    );
  }
}

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepositoryImpl(ref.watch(appDatabaseProvider));
});

final settingsNotifierProvider =
    AsyncNotifierProvider<SettingsNotifier, StoreSetting>(SettingsNotifier.new);
