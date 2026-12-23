import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores local invoice/document attachments under `<app documents>/attachments`.
class AttachmentService {
  const AttachmentService();

  Future<Directory> attachmentsDirectory({
    String folder = 'purchases',
    Directory? override,
  }) async {
    final base = override ?? await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'attachments', folder));
    await dir.create(recursive: true);
    return dir;
  }

  /// Copies [sourcePath] into the managed attachments directory and returns
  /// the stored file path. Throws [FileSystemException] if source is missing.
  Future<String> copyPurchaseAttachment(
    String sourcePath, {
    String? prefix,
    Directory? overrideDir,
  }) => _copyInto(
    sourcePath,
    folder: 'purchases',
    prefix: prefix,
    overrideDir: overrideDir,
  );

  /// Copies a store logo image into `<app documents>/attachments/branding`.
  Future<String> copyLogoAttachment(
    String sourcePath, {
    Directory? overrideDir,
  }) => _copyInto(
    sourcePath,
    folder: 'branding',
    prefix: 'logo',
    overrideDir: overrideDir,
  );

  /// Copies a prescription scan/PDF into `<app documents>/attachments/prescriptions`.
  Future<String> copyPrescriptionAttachment(
    String sourcePath, {
    String? prefix,
    Directory? overrideDir,
  }) => _copyInto(
    sourcePath,
    folder: 'prescriptions',
    prefix: prefix,
    overrideDir: overrideDir,
  );

  Future<String> _copyInto(
    String sourcePath, {
    required String folder,
    String? prefix,
    Directory? overrideDir,
  }) async {
    final trimmed = sourcePath.trim();
    final source = File(trimmed);
    if (!await source.exists()) {
      throw FileSystemException('File not found', trimmed);
    }
    final dir = await attachmentsDirectory(
      folder: folder,
      override: overrideDir,
    );
    final baseName = p.basename(trimmed).replaceAll(RegExp(r'[^\w.\-]+'), '_');
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final name = prefix == null
        ? '${stamp}_$baseName'
        : '${prefix}_${stamp}_$baseName';
    final dest = File(p.join(dir.path, name));
    await source.copy(dest.path);
    return dest.path;
  }

  /// Opens a native Windows file-picker dialog when running on Windows;
  /// returns `null` if cancelled or unsupported on the current platform.
  Future<String?> pickFilePath({
    String filter =
        'Invoices (*.pdf;*.png;*.jpg;*.jpeg)|*.pdf;*.png;*.jpg;*.jpeg|All files (*.*)|*.*',
    String title = 'Select supplier invoice',
  }) async {
    if (!Platform.isWindows) return null;
    try {
      final script =
          '''
Add-Type -AssemblyName System.Windows.Forms
\$dialog = New-Object System.Windows.Forms.OpenFileDialog
\$dialog.Filter = "$filter"
\$dialog.Title = "$title"
if (\$dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output \$dialog.FileName
}
''';
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-STA',
        '-Command',
        script,
      ]);
      if (result.exitCode != 0) return null;
      final out = result.stdout.toString().trim();
      return out.isEmpty ? null : out;
    } catch (_) {
      return null;
    }
  }

  /// Opens an attached file in the OS default viewer when supported.
  Future<bool> openAttachment(String path) async {
    final file = File(path);
    if (!await file.exists()) return false;
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', path]);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [path]);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [path]);
        return true;
      }
    } catch (_) {
      return false;
    }
    return false;
  }
}
