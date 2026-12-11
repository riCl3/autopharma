import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/utils/date_utils.dart';
import 'package:autopharma/features/customers/data/customer_repository.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';

/// Sales window the analytics aggregate over. The UI slices shorter ranges
/// (30/90 days) out of [ReportsData.daily]; the breakdown panels describe
/// this full window in their subtitles.
const reportsWindowDays = 180;

/// One day of trading: revenue, order count and units sold.
class DailyPoint {
  const DailyPoint({
    required this.date,
    required this.cents,
    required this.orders,
    required this.units,
  });

  final DateTime date;
  final int cents;
  final int orders;
  final int units;
}

/// Revenue/units for one medicine over the reports window.
class MedicineSales {
  const MedicineSales({
    required this.name,
    required this.revenueCents,
    required this.units,
  });

  final String name;
  final int revenueCents;
  final int units;
}

/// Spend for one named customer over the reports window.
class CustomerSpend {
  const CustomerSpend({
    required this.name,
    required this.revenueCents,
    required this.orders,
  });

  final String name;
  final int revenueCents;
  final int orders;
}

/// A labelled count used by the small bar/donut panels.
class CountBucket {
  const CountBucket(this.label, this.count);

  final String label;
  final int count;
}

/// Everything the analytics page renders, pre-aggregated in the repository
/// so widgets stay dumb.
class ReportsData {
  const ReportsData({
    required this.daily,
    required this.weekdayCents,
    required this.timeOfDay,
    required this.topMedicines,
    required this.totalCustomers,
    required this.repeatCustomers,
    required this.oneTimeCustomers,
    required this.walkInRevenueCents,
    required this.knownCustomerRevenueCents,
    required this.topCustomers,
    required this.inStockCount,
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.usableUnits,
    required this.expiredUnits,
    required this.stockValueCents,
    required this.expiryBuckets,
    required this.adjustmentsByReason,
  });

  /// Zero-filled last [reportsWindowDays] days, oldest first.
  final List<DailyPoint> daily;

  /// Revenue per weekday (Mon..Sun) inside the window. Length 7.
  final List<int> weekdayCents;

  /// Revenue/orders bucketed Morning/Afternoon/Evening/Night. Length 4.
  final List<CountBucket> timeOfDay;

  /// Bestsellers by revenue, descending (window).
  final List<MedicineSales> topMedicines;

  final int totalCustomers;
  final int repeatCustomers;
  final int oneTimeCustomers;
  final int walkInRevenueCents;
  final int knownCustomerRevenueCents;
  final List<CustomerSpend> topCustomers;

  final int inStockCount;
  final int lowStockCount;
  final int outOfStockCount;
  final int usableUnits;
  final int expiredUnits;

  /// Retail value of usable stock at each medicine's selling price.
  final int stockValueCents;

  /// Batch counts by expiry window (see inventory UI for the same buckets).
  final List<CountBucket> expiryBuckets;

  /// Stock adjustment events by reason.
  final List<CountBucket> adjustmentsByReason;

  bool get hasSales => daily.any((d) => d.cents > 0);
}

/// Aggregates raw rows into [ReportsData]. Pure: no DB access, so it is
/// unit-testable with hand-built drift rows.
ReportsData buildReportsData({
  required List<Sale> sales,
  required List<SaleItem> saleItems,
  required List<InventoryItem> inventoryItems,
  required List<Customer> customers,
  required List<StockAdjustment> adjustments,
  DateTime? now,
}) {
  final today = DateUtils.startOfDay(now ?? DateTime.now());
  final windowStart = today.subtract(
    const Duration(days: reportsWindowDays - 1),
  );

  final itemsBySale = <String, List<SaleItem>>{};
  for (final item in saleItems) {
    itemsBySale.putIfAbsent(item.saleId, () => []).add(item);
  }
  final medicineName = {
    for (final item in inventoryItems) item.medicine.id: item.medicine.name,
  };
  final customerName = {for (final c in customers) c.id: c.name};

  // --- daily series (zero-filled) -------------------------------------------
  final dailyByKey = <String, DailyPoint>{};
  for (var i = 0; i < reportsWindowDays; i++) {
    final day = windowStart.add(Duration(days: i));
    dailyByKey[DateUtils.iso(day)] = DailyPoint(
      date: day,
      cents: 0,
      orders: 0,
      units: 0,
    );
  }

  final weekdayCents = List<int>.filled(7, 0);
  var morning = 0, afternoon = 0, evening = 0, night = 0;

  final medicineRevenue = <String, int>{};
  final medicineUnits = <String, int>{};
  final customerRevenue = <String, int>{};
  final customerOrders = <String, int>{};
  var walkInCents = 0;

  for (final sale in sales) {
    final day = DateUtils.startOfDay(sale.saleDate);
    if (day.isBefore(windowStart) || day.isAfter(today)) continue;

    final units = (itemsBySale[sale.id] ?? const []).fold<int>(
      0,
      (sum, item) => sum + item.quantity,
    );
    final key = DateUtils.iso(day);
    final point = dailyByKey[key]!;
    dailyByKey[key] = DailyPoint(
      date: point.date,
      cents: point.cents + sale.totalCents,
      orders: point.orders + 1,
      units: point.units + units,
    );

    weekdayCents[sale.saleDate.weekday - 1] += sale.totalCents;
    final hour = sale.saleDate.hour;
    if (hour >= 6 && hour < 12) {
      morning++;
    } else if (hour >= 12 && hour < 18) {
      afternoon++;
    } else if (hour >= 18 && hour < 22) {
      evening++;
    } else {
      night++;
    }

    for (final item in itemsBySale[sale.id] ?? const <SaleItem>[]) {
      medicineRevenue[item.medicineId] =
          (medicineRevenue[item.medicineId] ?? 0) + item.subtotalCents;
      medicineUnits[item.medicineId] =
          (medicineUnits[item.medicineId] ?? 0) + item.quantity;
    }

    final customerId = sale.customerId;
    if (customerId == null) {
      walkInCents += sale.totalCents;
    } else {
      customerRevenue[customerId] =
          (customerRevenue[customerId] ?? 0) + sale.totalCents;
      customerOrders[customerId] = (customerOrders[customerId] ?? 0) + 1;
    }
  }

  final daily = dailyByKey.values.toList()
    ..sort((a, b) => a.date.compareTo(b.date));

  // --- bestsellers ------------------------------------------------------------
  final topMedicines =
      medicineRevenue.entries
          .map(
            (e) => MedicineSales(
              name: medicineName[e.key] ?? 'Unknown medicine',
              revenueCents: e.value,
              units: medicineUnits[e.key] ?? 0,
            ),
          )
          .toList()
        ..sort((a, b) => b.revenueCents.compareTo(a.revenueCents));

  // --- customers --------------------------------------------------------------
  final knownCents = customerRevenue.values.fold<int>(0, (s, v) => s + v);
  final topCustomers =
      customerRevenue.entries
          .map(
            (e) => CustomerSpend(
              name: customerName[e.key] ?? 'Walk-in customer',
              revenueCents: e.value,
              orders: customerOrders[e.key] ?? 0,
            ),
          )
          .toList()
        ..sort((a, b) => b.revenueCents.compareTo(a.revenueCents));

  // --- inventory health ---------------------------------------------------------
  var inStock = 0, lowStock = 0, outOfStock = 0;
  var usable = 0, expired = 0, stockValue = 0;
  var exp = 0, within30 = 0, within60 = 0, within90 = 0, later = 0;

  for (final item in inventoryItems) {
    if (item.isOutOfStock) {
      outOfStock++;
    } else if (item.isLowStock) {
      lowStock++;
    } else {
      inStock++;
    }
    usable += item.usableUnits;
    stockValue += item.usableUnits * item.medicine.sellPriceCents;

    for (final batch in item.batches) {
      if (isBatchExpired(batch.expiryDate)) {
        expired += batch.quantity;
        exp++;
        continue;
      }
      final expiry = batch.expiryDate;
      if (expiry == null) {
        later++;
        continue;
      }
      final days = DateUtils.startOfDay(expiry).difference(today).inDays;
      if (days <= 30) {
        within30++;
      } else if (days <= 60) {
        within60++;
      } else if (days <= 90) {
        within90++;
      } else {
        later++;
      }
    }
  }

  // --- adjustments --------------------------------------------------------------
  final adjustmentCounts = <String, int>{};
  for (final adjustment in adjustments) {
    final label =
        StockAdjustmentReason.fromDbValue(adjustment.reason)?.label ??
        adjustment.reason;
    adjustmentCounts[label] = (adjustmentCounts[label] ?? 0) + 1;
  }
  final adjustmentBuckets =
      adjustmentCounts.entries
          .map((e) => CountBucket(e.key, e.value))
          .toList()
        ..sort((a, b) => b.count.compareTo(a.count));

  return ReportsData(
    daily: daily,
    weekdayCents: weekdayCents,
    timeOfDay: [
      CountBucket('Morning', morning),
      CountBucket('Afternoon', afternoon),
      CountBucket('Evening', evening),
      CountBucket('Night', night),
    ],
    topMedicines: topMedicines,
    totalCustomers: customers.length,
    repeatCustomers: customerOrders.values.where((n) => n >= 2).length,
    oneTimeCustomers: customerOrders.values.where((n) => n == 1).length,
    walkInRevenueCents: walkInCents,
    knownCustomerRevenueCents: knownCents,
    topCustomers: topCustomers.take(5).toList(),
    inStockCount: inStock,
    lowStockCount: lowStock,
    outOfStockCount: outOfStock,
    usableUnits: usable,
    expiredUnits: expired,
    stockValueCents: stockValue,
    expiryBuckets: [
      CountBucket('Expired', exp),
      CountBucket('≤30d', within30),
      CountBucket('31–60d', within60),
      CountBucket('61–90d', within90),
      CountBucket('90d+', later),
    ],
    adjustmentsByReason: adjustmentBuckets,
  );
}

/// Reads sales/inventory/customers and aggregates them via [buildReportsData].
class ReportsRepository {
  ReportsRepository(this._sales, this._inventory, this._customers);

  final SaleRepository _sales;
  final InventoryRepository _inventory;
  final CustomerRepository _customers;

  Future<ReportsData> getAnalytics() async {
    final sales = await _sales.getAll();
    final items = await _sales.getAllItems();
    return buildReportsData(
      sales: sales,
      saleItems: items,
      inventoryItems: await _inventory.getInventoryItems(),
      customers: await _customers.getAll(),
      adjustments: await _inventory.getAdjustments(),
    );
  }
}
