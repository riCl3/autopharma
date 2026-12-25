import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/constants/app_constants.dart';
import 'package:autopharma/core/core_providers.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/inventory/data/medicine_repository.dart';
import 'package:autopharma/features/sales/domain/sale_notifier.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    db = AppDatabase.custom(NativeDatabase.memory());
    await seedInventoryIfEmpty(db);
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
  });

  tearDown(() => db.close());

  Future<void> addParacetamol() async {
    final meds = await MedicineRepositoryImpl(db).getAll();
    final paracetamol = meds.firstWhere((m) => m.id == 'med-paracetamol');
    container.read(saleNotifierProvider.notifier).addToCart(paracetamol);
  }

  test('discount within limit applies and persists on the sale', () async {
    await addParacetamol();
    final notifier = container.read(saleNotifierProvider.notifier);
    notifier.setDiscountPercent(10);

    var state = container.read(saleNotifierProvider).requireValue;
    // Paracetamol ₹5.00 = 500 cents; 10% → 50 off → 450.
    expect(state.subtotalCents, 500);
    expect(state.discountCents, 50);
    expect(state.totalCents, 450);

    await notifier.checkout();
    final sales = await db.select(db.sales).get();
    final sale = sales.single;
    expect(sale.subtotalCents, 500);
    expect(sale.discountCents, 50);
    expect(sale.totalCents, 450);
  });

  test('discount above the limit needs a manager override code', () async {
    await addParacetamol();
    final notifier = container.read(saleNotifierProvider.notifier);

    expect(
      () => notifier.setDiscountPercent(AppConstants.maxDiscountPercent + 1),
      throwsA(isA<ValidationException>()),
    );
    expect(
      () => notifier.setDiscountPercent(50, overrideCode: 'wrong'),
      throwsA(isA<ValidationException>()),
    );

    notifier.setDiscountPercent(
      AppConstants.maxDiscountPercent + 1,
      overrideCode: AppConstants.managerOverrideCode,
    );
    final state = container.read(saleNotifierProvider).requireValue;
    expect(state.discountOverride, isTrue);
    expect(state.discountPercent, AppConstants.maxDiscountPercent + 1);
  });

  test('setQuantity only updates the targeted line and keeps others', () async {
    final meds = await MedicineRepositoryImpl(db).getAll();
    final first = meds.firstWhere((m) => m.id == 'med-paracetamol');
    final second = meds.firstWhere((m) => m.id != 'med-paracetamol');
    await container.read(saleNotifierProvider.future);
    final notifier = container.read(saleNotifierProvider.notifier);

    notifier.addToCart(first);
    notifier.addToCart(first);
    notifier.addToCart(second);
    notifier.setQuantity(first.id, 3);

    final state = container.read(saleNotifierProvider).requireValue;
    expect(state.cart.length, 2);
    expect(
      state.cart.firstWhere((c) => c.medicineId == first.id).quantity,
      3,
    );
    expect(state.cart.firstWhere((c) => c.medicineId == second.id).quantity, 1);
  });

  test('invalid percents are rejected', () async {
    final notifier = container.read(saleNotifierProvider.notifier);
    expect(
      () => notifier.setDiscountPercent(-1),
      throwsA(isA<ValidationException>()),
    );
    expect(
      () => notifier.setDiscountPercent(101),
      throwsA(isA<ValidationException>()),
    );
  });

  test('checkout clears the discount with the cart', () async {
    await addParacetamol();
    final notifier = container.read(saleNotifierProvider.notifier);
    notifier.setDiscountPercent(10);
    await notifier.checkout();

    // Fresh state after invalidation: rebuild via future.
    final state = await container.read(saleNotifierProvider.future);
    expect(state.cart, isEmpty);
    expect(state.discountPercent, 0);
  });

  test('selected customer and exchange credit apply at checkout', () async {
    await container.read(saleNotifierProvider.future);
    final notifier = container.read(saleNotifierProvider.notifier);
    notifier.startExchange(
      customerId: 'cust-ex',
      customerName: 'Ex Customer',
      creditCents: 300,
      returnDocNo: 'SR/2026-27/0001',
    );
    await addParacetamol(); // ₹5.00 = 500 paise

    final state = container.read(saleNotifierProvider).requireValue;
    expect(state.customerId, 'cust-ex');
    expect(state.appliedExchangeCents, 300);
    expect(state.dueCents, 200);

    final sale = await notifier.checkout();
    expect(sale.customerId, 'cust-ex');
    expect(sale.paidCents, 300);
    expect(sale.dueCents, 200);
    expect(sale.notes, contains('SR/2026-27/0001'));
  });
}
