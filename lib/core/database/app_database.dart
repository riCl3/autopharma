import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

import 'tables/medicines.dart';
import 'tables/customers.dart';
import 'tables/sales.dart';
import 'tables/sale_items.dart';

part 'app_database.g.dart';

/// Local SQLite database (offline-only). No network, no sync.
@DriftDatabase(tables: [Medicines, Customers, Sales, SaleItems])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  @override
  int get schemaVersion => 1;
}

/// Opens (creating if needed) the database file in the app documents directory.
LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'autopharma.db'));
    return NativeDatabase(file);
  });
}
