import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';

/// Metadata for a backup file found in the backups directory.
class BackupFileInfo {
  const BackupFileInfo({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.modifiedAt,
    required this.isJson,
  });

  final String path;
  final String name;
  final int sizeBytes;
  final DateTime modifiedAt;
  final bool isJson;
}

/// Manages SQLite snapshots (`VACUUM INTO`), portable JSON exports,
/// backup listing, validation, and safe database restore.
class BackupService {
  const BackupService();

  static const Set<String> _requiredTables = {
    'medicines',
    'customers',
    'suppliers',
    'sales',
    'purchases',
  };

  Future<Directory> backupsDirectory({Directory? override}) async {
    final base = override ?? await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'backups'));
    await dir.create(recursive: true);
    return dir;
  }

  Future<File> databaseFile({Directory? overrideDir}) async {
    final dir = overrideDir ?? await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'autopharma.db'));
  }

  static String _timestamp() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}_'
        '${now.millisecond.toString().padLeft(3, '0')}';
  }

  /// Creates a consistent SQLite snapshot using `VACUUM INTO`.
  Future<File> createBackup(
    AppDatabase db, {
    Directory? overrideDir,
    String prefix = 'autopharma_backup',
  }) async {
    final dir = await backupsDirectory(override: overrideDir);
    final file = File(p.join(dir.path, '${prefix}_${_timestamp()}.db'));
    if (await file.exists()) {
      await file.delete();
    }
    await db.customStatement(
      'VACUUM INTO ?',
      [file.path],
    );
    return file;
  }

  /// Exports all database tables as a formatted JSON file for manual export.
  Future<File> exportJsonBackup(
    AppDatabase db, {
    Directory? overrideDir,
  }) async {
    final dir = await backupsDirectory(override: overrideDir);
    final file = File(p.join(dir.path, 'autopharma_export_${_timestamp()}.json'));

    final payload = <String, Object?>{
      'schemaVersion': db.schemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'tables': <String, Object?>{
        for (final table in db.allTables)
          table.actualTableName: [
            for (final row in await db.select(table).get())
              (row as Insertable).toColumns(false).map(
                (k, v) => MapEntry(
                  k,
                  v is Variable
                      ? (v.value is DateTime
                            ? (v.value as DateTime).toIso8601String()
                            : v.value)
                      : v.toString(),
                ),
              ),
          ],
      },
    };
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
    return file;
  }

  /// Lists `.db` and `.json` backup files newest first.
  Future<List<BackupFileInfo>> listBackups({Directory? overrideDir}) async {
    final dir = await backupsDirectory(override: overrideDir);
    if (!await dir.exists()) return const [];
    final items = <BackupFileInfo>[];
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final lower = entity.path.toLowerCase();
      if (!lower.endsWith('.db') && !lower.endsWith('.json')) continue;
      final stat = await entity.stat();
      items.add(
        BackupFileInfo(
          path: entity.path,
          name: p.basename(entity.path),
          sizeBytes: stat.size,
          modifiedAt: stat.modified,
          isJson: lower.endsWith('.json'),
        ),
      );
    }
    items.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return items;
  }

  /// Verifies [backupPath] is a valid SQLite database containing the core
  /// pharmacy tables and passing SQLite integrity check.
  Future<void> validateBackupDatabase(String backupPath) async {
    final file = File(backupPath.trim());
    if (!await file.exists()) {
      throw ValidationException('Backup file not found: $backupPath');
    }
    if (await file.length() == 0) {
      throw ValidationException('Backup file is empty');
    }
    final probe = AppDatabase.custom(NativeDatabase(file));
    try {
      final integrity = await probe
          .customSelect('PRAGMA integrity_check')
          .get();
      final status = integrity.isEmpty
          ? ''
          : integrity.first.read<String>('integrity_check');
      if (status.toLowerCase() != 'ok') {
        throw ValidationException('Backup file failed integrity check');
      }
      final tables = await probe
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
          .get()
          .then((rows) => rows.map((r) => r.read<String>('name')).toSet());
      final missing = _requiredTables.difference(tables);
      if (missing.isNotEmpty) {
        throw ValidationException(
          'File is not a valid pharmacy backup (missing: ${missing.join(', ')})',
        );
      }
    } catch (e) {
      if (e is ValidationException) rethrow;
      throw ValidationException('Invalid SQLite backup file: $e');
    } finally {
      await probe.close();
    }
  }

  /// Validates [backupPath], writes a safety pre-restore snapshot, closes
  /// [currentDb], and replaces `autopharma.db` with the backup contents.
  /// Callers should invalidate `appDatabaseProvider` immediately afterwards.
  Future<File?> restoreFromBackup({
    required String backupPath,
    required AppDatabase currentDb,
    Directory? overrideDbDir,
    Directory? overrideBackupDir,
  }) async {
    await validateBackupDatabase(backupPath);

    final target = await databaseFile(overrideDir: overrideDbDir);
    File? safetyBackup;
    if (await target.exists()) {
      try {
        safetyBackup = await createBackup(
          currentDb,
          overrideDir: overrideBackupDir,
          prefix: 'pre_restore',
        );
      } catch (_) {
        // Best-effort safety copy before closing active DB.
      }
    }

    await currentDb.close();
    for (final suffix in ['-wal', '-shm']) {
      final sidecar = File('${target.path}$suffix');
      if (await sidecar.exists()) {
        await sidecar.delete();
      }
    }
    await target.parent.create(recursive: true);
    await File(backupPath.trim()).copy(target.path);
    return safetyBackup;
  }

  /// Deletes a backup file from disk.
  Future<void> deleteBackup(String path) async {
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
