import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/data/demo_data_service.dart';
import 'package:autopharma/core/database/app_database.dart';

void main() {
  late AppDatabase db;
  late DemoDataService service;

  setUp(() {
    db = AppDatabase.custom(NativeDatabase.memory());
    service = DemoDataService(db);
  });

  tearDown(() => db.close());

  Future<int> countSales() async => (await db.select(db.sales).get()).length;
  Future<int> countMedicines() async =>
      (await db.select(db.medicines).get()).length;

  test('seedIfEmpty seeds once and is a no-op afterwards', () async {
    await service.seedIfEmpty();
    final medicines = await countMedicines();
    final sales = await countSales();
    expect(medicines, 8);
    expect(sales, greaterThan(300));

    await service.seedIfEmpty();
    expect(await countMedicines(), medicines);
    expect(await countSales(), sales);
  });

  test('reset clears stray data and reseeds deterministically', () async {
    await service.seedIfEmpty();
    final salesBefore = await countSales();

    await db
        .into(db.medicines)
        .insert(
          Medicine(
            id: 'stray-1',
            name: 'Stray',
            sellPriceCents: 100,
            stock: 1,
            minStockLevel: 1,
            gstRate: 12,
            prescriptionRequired: false,
            isActive: true,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        );
    expect(await countMedicines(), 9);

    await service.reset();
    expect(await countMedicines(), 8);
    expect(await countSales(), salesBefore);

    // Idempotent: a second reset yields the same dataset.
    await service.reset();
    expect(await countMedicines(), 8);
    expect(await countSales(), salesBefore);
  });
}
