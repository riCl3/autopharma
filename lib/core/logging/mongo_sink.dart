import 'dart:async';

import 'package:mongo_dart/mongo_dart.dart';

/// Writes diagnostics documents to a MongoDB Atlas cluster.
///
/// Uses the pure Dart `mongo_dart` driver, which supports `mongodb+srv://`
/// connection strings and TLS on Windows. The connection is opened lazily so
/// app start is never blocked by the network.
///
/// All methods return `false` on failure and never throw.
class MongoSink {
  MongoSink({required this.uri, required this.databaseName});

  final String uri;
  final String databaseName;

  Db? _db;
  Future<Db?>? _connecting;
  bool _closed = false;

  static const Duration _connectTimeout = Duration(seconds: 8);
  static const Duration _writeTimeout = Duration(seconds: 10);

  Future<Db?> _connection() async {
    if (_closed) return null;
    final current = _db;
    if (current != null && current.isConnected) return current;

    final pending = _connecting;
    if (pending != null) return pending;

    final future = _open();
    _connecting = future;
    try {
      return await future;
    } finally {
      _connecting = null;
    }
  }

  Future<Db?> _open() async {
    try {
      await _dropConnection();
      final db = await Db.create(uri);
      await db.open().timeout(_connectTimeout);
      if (_closed) {
        await _safeClose(db);
        return null;
      }
      _db = db;
      return db;
    } catch (_) {
      await _dropConnection();
      return null;
    }
  }

  /// Inserts [documents] into [collection]. Returns true on success.
  Future<bool> insertMany(
    String collection,
    List<Map<String, dynamic>> documents,
  ) async {
    if (documents.isEmpty) return true;
    if (_closed) return false;
    try {
      final db = await _connection();
      if (db == null) return false;
      await db
          .collection(collection)
          .insertMany(documents)
          .timeout(_writeTimeout);
      return true;
    } catch (_) {
      await _dropConnection();
      return false;
    }
  }

  Future<void> _dropConnection() async {
    final db = _db;
    _db = null;
    if (db != null) await _safeClose(db);
  }

  Future<void> _safeClose(Db db) async {
    try {
      await db.close().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Ignore close errors; the connection is dropped either way.
    }
  }

  Future<void> close() async {
    _closed = true;
    await _dropConnection();
  }
}
