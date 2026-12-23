import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:autopharma/core/database/app_database.dart';

/// Singleton local database provider. One connection shared by all repositories.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
