import 'dart:io';

import 'package:path/path.dart' as p;

/// Loads key/value pairs from a `.env` file without needing a plugin or
/// bundling the file into the app binary.
///
/// Search order:
/// 1. `<current working directory>/.env` and its parent directories (up to 6).
/// 2. `<executable directory>/.env` and its parent directories (up to 6).
///
/// Missing or unreadable files simply yield an empty map. The loader never
/// throws so a bad `.env` cannot prevent the app from starting.
class EnvFile {
  EnvFile._();

  static const int _maxParentLookups = 6;

  static Future<Map<String, String>> load() async {
    final file = _findFile();
    if (file == null) return const {};
    try {
      return parse(await file.readAsString());
    } catch (_) {
      return const {};
    }
  }

  static File? _findFile() {
    final candidates = <String>[];
    void addChain(Directory start) {
      var dir = start;
      for (var i = 0; i <= _maxParentLookups; i++) {
        candidates.add(p.join(dir.path, '.env'));
        final parent = dir.parent;
        if (parent.path == dir.path) break;
        dir = parent;
      }
    }

    try {
      addChain(Directory.current);
    } catch (_) {
      // Ignore unavailable working directory.
    }
    try {
      addChain(File(Platform.resolvedExecutable).parent);
    } catch (_) {
      // Ignore unavailable executable path.
    }

    final seen = <String>{};
    for (final path in candidates) {
      final normalized = p.normalize(p.absolute(path)).toLowerCase();
      if (!seen.add(normalized)) continue;
      try {
        final file = File(path);
        if (file.existsSync()) return file;
      } catch (_) {
        // Keep looking.
      }
    }
    return null;
  }

  /// Parses `.env` content supporting comments, blank lines, an optional
  /// `export ` prefix and single/double quoted values.
  static Map<String, String> parse(String contents) {
    final result = <String, String>{};
    for (final rawLine in contents.split(RegExp(r'\r?\n'))) {
      var line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('export ')) {
        line = line.substring('export '.length).trimLeft();
      }
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      final key = line.substring(0, eq).trim();
      if (key.isEmpty) continue;
      var value = line.substring(eq + 1).trim();
      if (value.length >= 2) {
        final first = value[0];
        final last = value[value.length - 1];
        if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
          value = value.substring(1, value.length - 1);
          if (first == '"') {
            value = value
                .replaceAll(r'\n', '\n')
                .replaceAll(r'\r', '\r')
                .replaceAll(r'\t', '\t')
                .replaceAll(r'\"', '"')
                .replaceAll(r'\\', r'\');
          }
        }
      }
      result[key] = value;
    }
    return result;
  }
}
