import 'dart:math';

import 'package:drift/drift.dart';

import 'package:autopharma/core/database/app_database.dart';

/// Demo customers used when the customers table is empty.
const _demoCustomers = [
  ('Aarav Sharma', '98765 43102'),
  ('Priya Nair', '98120 77451'),
  ('Rohan Mehta', '99204 11863'),
  ('Sneha Iyer', '98455 90217'),
  ('Vikram Singh', '98111 33648'),
  ('Ananya Gupta', '99001 55290'),
  ('Kabir Patel', '98230 66714'),
  ('Meera Joshi', '97420 88135'),
  ('Arjun Kumar', '96543 20987'),
  ('Divya Reddy', '93980 11426'),
  ('Rahul Verma', '98184 77302'),
  ('Sara Thomas', '97451 66098'),
];

/// Seeds ~180 days of realistic demo sales (and customers, when the table
/// is empty) so the dashboard and analytics can be verified before POS
/// billing writes real sales. Deterministic (fixed-seed PRNG): the same
/// dataset is generated on every fresh install.
///
/// No-op once any sale exists, or when there are no medicines yet — call
/// `seedInventoryIfEmpty` first.
Future<void> seedDemoSalesIfEmpty(AppDatabase db) async {
  final existingSales = await db.select(db.sales).get();
  if (existingSales.isNotEmpty) return;

  final medicines = await db.select(db.medicines).get();
  if (medicines.isEmpty) return;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final rng = Random(42);

  // --- customers --------------------------------------------------------------
  var customers = await db.select(db.customers).get();
  if (customers.isEmpty) {
    customers = [
      for (var i = 0; i < _demoCustomers.length; i++)
        Customer(
          id: 'cust-demo-${i + 1}',
          name: _demoCustomers[i].$1,
          phone: _demoCustomers[i].$2,
          createdAt: today.subtract(const Duration(days: 170)),
        ),
    ];
    await db.batch((b) => b.insertAll(db.customers, customers));
  }
  // Earlier customers buy more often (repeat/chronic buyers).
  final customerWeights = [for (var i = 0; i < customers.length; i++) 16 - i];

  // --- sales --------------------------------------------------------------------
  // Popularity weights keyed by the seeded medicine ids; unknown ids fall
  // back to a flat weight so real catalogues still get plausible sales.
  const popularity = {
    'med-paracetamol': 30,
    'med-vitamin-c': 18,
    'med-ibuprofen': 14,
    'med-omeprazole': 12,
    'med-amoxicillin': 10,
    'med-metformin': 8,
    'med-zyrtec': 5,
    'med-insulin': 3,
  };
  final medWeights = [for (final m in medicines) popularity[m.id] ?? 10];

  T pickWeighted<T>(List<T> values, List<int> weights) {
    var roll = rng.nextInt(weights.fold<int>(0, (s, w) => s + w));
    for (var i = 0; i < values.length; i++) {
      roll -= weights[i];
      if (roll < 0) return values[i];
    }
    return values.last;
  }

  const busyHours = [9, 10, 10, 11, 12, 13, 16, 17, 18, 19, 19, 20];

  final sales = <Sale>[];
  final items = <SaleItemsCompanion>[];
  var saleNumber = 0;

  for (var daysAgo = 179; daysAgo >= 0; daysAgo--) {
    final day = today.subtract(Duration(days: daysAgo));
    final growth = 1 + (179 - daysAgo) / 179 * 0.6;
    final weekday = day.weekday;
    final weekdayFactor = weekday == DateTime.sunday
        ? 0.55
        : weekday == DateTime.saturday
        ? 0.9
        : 1.15;
    var orders = (3.2 * growth * weekdayFactor * (0.6 + rng.nextDouble() * 0.9))
        .round();
    if (daysAgo == 0) orders = min(orders, 3);
    orders = orders.clamp(0, 9);

    for (var o = 0; o < orders; o++) {
      final hour = busyHours[rng.nextInt(busyHours.length)];
      final minute = rng.nextInt(60);
      final soldAt = DateTime(day.year, day.month, day.day, hour, minute);
      if (soldAt.isAfter(now)) continue;

      saleNumber++;
      final saleId = 'sale-demo-${saleNumber.toString().padLeft(4, '0')}';

      final customerId = rng.nextDouble() < 0.55
          ? pickWeighted(customers, customerWeights).id
          : null;

      final itemCount =
          1 +
          (rng.nextDouble() < 0.3 ? 1 : 0) +
          (rng.nextDouble() < 0.1 ? 1 : 0);
      final chosen = <Medicine>{};
      var total = 0;
      for (var k = 0; k < itemCount; k++) {
        var medicine = pickWeighted(medicines, medWeights);
        var guard = 0;
        while (chosen.contains(medicine) && guard++ < 8) {
          medicine = pickWeighted(medicines, medWeights);
        }
        chosen.add(medicine);
        final qty = rng.nextDouble() < 0.25
            ? 2
            : (rng.nextDouble() < 0.06 ? 3 : 1);
        final subtotal = qty * medicine.sellPriceCents;
        total += subtotal;
        items.add(
          SaleItemsCompanion(
            saleId: Value(saleId),
            medicineId: Value(medicine.id),
            quantity: Value(qty),
            unitPriceCents: Value(medicine.sellPriceCents),
            subtotalCents: Value(subtotal),
          ),
        );
      }

      sales.add(
        Sale(
          id: saleId,
          customerId: customerId,
          totalCents: total,
          subtotalCents: total,
          discountCents: 0,
          saleDate: soldAt,
          createdAt: soldAt,
        ),
      );
    }
  }

  if (sales.isEmpty) return;
  await db.transaction(() async {
    await db.batch((b) {
      b.insertAll(db.sales, sales);
      b.insertAll(db.saleItems, items);
    });
  });
}
