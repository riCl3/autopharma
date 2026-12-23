import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/utils/date_utils.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/inventory/domain/low_stock_service.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';

/// Sales window the analytics charts aggregate over.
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

/// Revenue/units/profit for one medicine over the selected period.
class MedicineSales {
  const MedicineSales({
    required this.name,
    required this.revenueCents,
    required this.units,
    this.taxableCents = 0,
    this.taxCents = 0,
    this.costCents = 0,
  });

  final String name;
  final int revenueCents;
  final int units;
  final int taxableCents;
  final int taxCents;
  final int costCents;

  int get profitCents =>
      (taxableCents > 0 ? taxableCents : revenueCents) - costCents;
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

class SalesPeriodRow {
  const SalesPeriodRow({
    required this.label,
    required this.billsCount,
    required this.subtotalCents,
    required this.discountCents,
    required this.taxableCents,
    required this.taxCents,
    required this.totalCents,
    required this.profitCents,
  });

  final String label;
  final int billsCount;
  final int subtotalCents;
  final int discountCents;
  final int taxableCents;
  final int taxCents;
  final int totalCents;
  final int profitCents;
}

class PurchaseReportRow {
  const PurchaseReportRow({
    required this.docNumber,
    required this.invoiceDate,
    required this.supplierName,
    required this.invoiceNo,
    required this.taxableCents,
    required this.taxCents,
    required this.totalCents,
    required this.paidCents,
    required this.dueCents,
  });

  final String docNumber;
  final DateTime invoiceDate;
  final String supplierName;
  final String? invoiceNo;
  final int taxableCents;
  final int taxCents;
  final int totalCents;
  final int paidCents;
  final int dueCents;
}

class GstSlabRow {
  const GstSlabRow({
    required this.gstRate,
    required this.lineCount,
    required this.taxableCents,
    required this.taxCents,
    required this.grossCents,
  });

  final int gstRate;
  final int lineCount;
  final int taxableCents;
  final int taxCents;
  final int grossCents;

  int get cgstCents => taxCents ~/ 2;
  int get sgstCents => taxCents - cgstCents;
}

class PaymentMethodRow {
  const PaymentMethodRow({
    required this.mode,
    required this.label,
    required this.count,
    required this.amountCents,
  });

  final String mode;
  final String label;
  final int count;
  final int amountCents;
}

class CustomerDueRow {
  const CustomerDueRow({
    required this.customerId,
    required this.name,
    required this.phone,
    required this.billsCount,
    required this.totalBilledCents,
    required this.outstandingCents,
  });

  final String customerId;
  final String name;
  final String? phone;
  final int billsCount;
  final int totalBilledCents;
  final int outstandingCents;
}

class SupplierOutstandingRow {
  const SupplierOutstandingRow({
    required this.supplierId,
    required this.name,
    required this.phone,
    required this.gstin,
    required this.purchasesCents,
    required this.paymentsCents,
    required this.returnsCents,
    required this.outstandingCents,
    required this.creditLimitCents,
  });

  final String supplierId;
  final String name;
  final String? phone;
  final String? gstin;
  final int purchasesCents;
  final int paymentsCents;
  final int returnsCents;
  final int outstandingCents;
  final int? creditLimitCents;
}

class CurrentStockRow {
  const CurrentStockRow({
    required this.medicineName,
    required this.category,
    required this.rack,
    required this.batchCount,
    required this.usableUnits,
    required this.expiredUnits,
    required this.costValueCents,
    required this.retailValueCents,
  });

  final String medicineName;
  final String? category;
  final String? rack;
  final int batchCount;
  final int usableUnits;
  final int expiredUnits;
  final int costValueCents;
  final int retailValueCents;
}

class LowStockReportRow {
  const LowStockReportRow({
    required this.medicineName,
    required this.usableUnits,
    required this.minStockLevel,
    required this.shortfall,
  });

  final String medicineName;
  final int usableUnits;
  final int minStockLevel;
  final int shortfall;
}

class ExpiryReportRow {
  const ExpiryReportRow({
    required this.medicineName,
    required this.batchNumber,
    required this.expiryDate,
    required this.daysDelta,
    required this.quantity,
    required this.costValueCents,
  });

  final String medicineName;
  final String batchNumber;
  final DateTime expiryDate;
  /// Positive = days until expiry; negative = days past expiry.
  final int daysDelta;
  final int quantity;
  final int costValueCents;
}

class StockAdjustmentRow {
  const StockAdjustmentRow({
    required this.date,
    required this.medicineName,
    required this.batchNumber,
    required this.reason,
    required this.quantityDelta,
    required this.note,
  });

  final DateTime date;
  final String medicineName;
  final String batchNumber;
  final String reason;
  final int quantityDelta;
  final String? note;
}

class BranchReportRow {
  const BranchReportRow({
    required this.branchId,
    required this.branchName,
    required this.branchCode,
    required this.billsCount,
    required this.revenueCents,
    required this.taxCents,
    required this.profitCents,
    required this.purchasesCents,
    required this.stockUnits,
    required this.stockValueCents,
  });

  final String branchId;
  final String branchName;
  final String branchCode;
  final int billsCount;
  final int revenueCents;
  final int taxCents;
  final int profitCents;
  final int purchasesCents;
  final int stockUnits;
  final int stockValueCents;
}

/// Everything the analytics and reports hub renders, pre-aggregated in the
/// repository so widgets stay dumb.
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
    this.rangeFrom,
    this.rangeTo,
    this.dailySalesReport = const [],
    this.monthlySalesReport = const [],
    this.yearlySalesReport = const [],
    this.purchaseReport = const [],
    this.periodGrossSalesCents = 0,
    this.periodTaxableSalesCents = 0,
    this.periodCogsCents = 0,
    this.periodGrossProfitCents = 0,
    this.gstSummary = const [],
    this.paymentSummary = const [],
    this.customerDues = const [],
    this.supplierOutstandings = const [],
    this.currentStockReport = const [],
    this.lowStockReport = const [],
    this.expiryReport = const [],
    this.expiredStockReport = const [],
    this.adjustmentHistoryReport = const [],
    this.medicineSalesReport = const [],
    this.branchSummary = const [],
    this.selectedBranchId,
  });

  final List<DailyPoint> daily;
  final List<int> weekdayCents;
  final List<CountBucket> timeOfDay;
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
  final int stockValueCents;
  final List<CountBucket> expiryBuckets;
  final List<CountBucket> adjustmentsByReason;

  // Date-filtered tabular financial & stock reports (§10)
  final DateTime? rangeFrom;
  final DateTime? rangeTo;
  final List<SalesPeriodRow> dailySalesReport;
  final List<SalesPeriodRow> monthlySalesReport;
  final List<SalesPeriodRow> yearlySalesReport;
  final List<PurchaseReportRow> purchaseReport;
  final int periodGrossSalesCents;
  final int periodTaxableSalesCents;
  final int periodCogsCents;
  final int periodGrossProfitCents;
  final List<GstSlabRow> gstSummary;
  final List<PaymentMethodRow> paymentSummary;
  final List<CustomerDueRow> customerDues;
  final List<SupplierOutstandingRow> supplierOutstandings;
  final List<CurrentStockRow> currentStockReport;
  final List<LowStockReportRow> lowStockReport;
  final List<ExpiryReportRow> expiryReport;
  final List<ExpiryReportRow> expiredStockReport;
  final List<StockAdjustmentRow> adjustmentHistoryReport;
  final List<MedicineSales> medicineSalesReport;
  final List<BranchReportRow> branchSummary;
  final String? selectedBranchId;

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
  List<Purchase> purchases = const [],
  List<Supplier> suppliers = const [],
  List<SupplierPayment> supplierPayments = const [],
  List<PurchaseReturn> purchaseReturns = const [],
  List<Payment> payments = const [],
  List<SaleReturn> saleReturns = const [],
  List<CustomerPayment> customerPayments = const [],
  List<Branch> branches = const [],
  String? branchId,
  DateTime? from,
  DateTime? to,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final today = DateUtils.startOfDay(clock);
  final windowStart = today.subtract(
    const Duration(days: reportsWindowDays - 1),
  );
  final filterFrom = DateUtils.startOfDay(
    from ?? today.subtract(const Duration(days: 29)),
  );
  final filterTo = DateUtils.startOfDay(to ?? today);

  bool inFilterRange(DateTime dt) {
    final day = DateUtils.startOfDay(dt);
    return !day.isBefore(filterFrom) && !day.isAfter(filterTo);
  }

  // --- Pre-filter branch-wise comparison (§14) ------------------------------
  final allCompletedSales = sales.where((s) => s.status == 'completed').toList();
  final allItemsBySale = <String, List<SaleItem>>{};
  for (final item in saleItems) {
    allItemsBySale.putIfAbsent(item.saleId, () => []).add(item);
  }
  final allMedById = {for (final i in inventoryItems) i.medicine.id: i.medicine};
  final allBatchById = {
    for (final i in inventoryItems)
      for (final b in i.batches) b.id: b,
  };
  final branchMap = <String, Branch>{for (final b in branches) b.id: b};
  final branchIds = <String>{
    ...branchMap.keys,
    if (branchId != null) BranchConstants.resolve(branchId),
    for (final s in allCompletedSales) BranchConstants.resolve(s.branchId),
    for (final p in purchases) BranchConstants.resolve(p.branchId),
    for (final i in inventoryItems)
      for (final b in i.batches) BranchConstants.resolve(b.branchId),
  };
  if (branchIds.isEmpty) branchIds.add(BranchConstants.mainBranchId);

  final branchSummary = <BranchReportRow>[];
  for (final bid in branchIds) {
    if (branchId != null && BranchConstants.resolve(branchId) != bid) continue;
    final bMeta = branchMap[bid];
    var bills = 0;
    var rev = 0;
    var tax = 0;
    var profit = 0;
    for (final s in allCompletedSales) {
      if (BranchConstants.resolve(s.branchId) != bid || !inFilterRange(s.saleDate)) {
        continue;
      }
      bills++;
      rev += s.totalCents;
      tax += s.taxCents;
      final lines = allItemsBySale[s.id] ?? const <SaleItem>[];
      var cost = 0;
      var lineTaxable = 0;
      for (final line in lines) {
        final unitCost =
            line.costCents ??
            (line.batchId != null
                ? allBatchById[line.batchId]?.purchasePriceCents
                : null) ??
            allMedById[line.medicineId]?.purchasePriceCents ??
            0;
        cost += line.quantity * unitCost;
        lineTaxable += line.taxableCents > 0
            ? line.taxableCents
            : line.lineTotalCents;
      }
      final effectiveTaxable =
          s.taxableCents > 0 ? s.taxableCents : lineTaxable;
      profit += effectiveTaxable - cost;
    }

    var purCents = 0;
    for (final p in purchases) {
      if (BranchConstants.resolve(p.branchId) == bid &&
          inFilterRange(p.invoiceDate)) {
        purCents += p.totalCents;
      }
    }

    var stockUnits = 0;
    var stockVal = 0;
    for (final item in inventoryItems) {
      for (final b in item.batches) {
        if (BranchConstants.resolve(b.branchId) != bid) continue;
        final u = usableQuantity(b);
        if (u <= 0) continue;
        stockUnits += u;
        final unitCost =
            b.purchasePriceCents ?? item.medicine.purchasePriceCents ?? 0;
        stockVal += u * unitCost;
      }
    }

    branchSummary.add(
      BranchReportRow(
        branchId: bid,
        branchName: bMeta?.name ??
            (bid == BranchConstants.mainBranchId
                ? BranchConstants.mainBranchName
                : bid),
        branchCode: bMeta?.code ??
            (bid == BranchConstants.mainBranchId
                ? BranchConstants.mainBranchCode
                : bid.toUpperCase()),
        billsCount: bills,
        revenueCents: rev,
        taxCents: tax,
        profitCents: profit,
        purchasesCents: purCents,
        stockUnits: stockUnits,
        stockValueCents: stockVal,
      ),
    );
  }
  branchSummary.sort((a, b) => b.revenueCents.compareTo(a.revenueCents));

  if (branchId != null) {
    final targetBranch = BranchConstants.resolve(branchId);
    sales = sales
        .where((s) => BranchConstants.resolve(s.branchId) == targetBranch)
        .toList();
    purchases = purchases
        .where((p) => BranchConstants.resolve(p.branchId) == targetBranch)
        .toList();
    adjustments = adjustments
        .where((a) => BranchConstants.resolve(a.branchId) == targetBranch)
        .toList();
    inventoryItems = [
      for (final item in inventoryItems)
        InventoryItem(
          medicine: item.medicine,
          batches: item.batches
              .where((b) => BranchConstants.resolve(b.branchId) == targetBranch)
              .toList(),
        ),
    ];
  }

  final completedSales = sales.where((s) => s.status == 'completed').toList();

  final itemsBySale = <String, List<SaleItem>>{};
  for (final item in saleItems) {
    itemsBySale.putIfAbsent(item.saleId, () => []).add(item);
  }
  final paymentsBySale = <String, List<Payment>>{};
  for (final p in payments) {
    paymentsBySale.putIfAbsent(p.saleId, () => []).add(p);
  }
  final medById = {for (final i in inventoryItems) i.medicine.id: i.medicine};
  final batchById = {
    for (final i in inventoryItems)
      for (final b in i.batches) b.id: b,
  };
  final medicineName = {
    for (final item in inventoryItems) item.medicine.id: item.medicine.name,
  };
  final customerName = {for (final c in customers) c.id: c.name};
  final supplierName = {for (final s in suppliers) s.id: s.name};

  // --- daily analytics series (180-day window) ------------------------------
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

  for (final sale in completedSales) {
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

  // --- Date-filtered Sales, Profit, GST & Payment reports (§10) -------------
  final dailyAgg = <String, _PeriodAcc>{};
  final monthlyAgg = <String, _PeriodAcc>{};
  final yearlyAgg = <String, _PeriodAcc>{};
  final gstAgg = <int, _GstAcc>{};
  final medSalesAgg = <String, _MedSalesAcc>{};

  var periodGross = 0;
  var periodTaxable = 0;
  var periodCogs = 0;
  final payCounts = <String, int>{
    SalePaymentModes.cash: 0,
    SalePaymentModes.upi: 0,
    SalePaymentModes.card: 0,
    SalePaymentModes.credit: 0,
  };
  final payAmounts = <String, int>{
    SalePaymentModes.cash: 0,
    SalePaymentModes.upi: 0,
    SalePaymentModes.card: 0,
    SalePaymentModes.credit: 0,
  };

  for (final sale in completedSales) {
    if (!inFilterRange(sale.saleDate)) continue;

    final saleLines = itemsBySale[sale.id] ?? const <SaleItem>[];
    var saleCost = 0;
    var saleTaxableFromLines = 0;
    for (final item in saleLines) {
      final netExGst = item.taxableCents > 0
          ? item.taxableCents
          : item.lineTotalCents;
      final lineGross = item.lineTotalCents > 0
          ? item.lineTotalCents
          : item.subtotalCents;
      final unitCost =
          item.costCents ??
          (item.batchId != null
              ? batchById[item.batchId]?.purchasePriceCents
              : null) ??
          medById[item.medicineId]?.purchasePriceCents ??
          0;
      final lineCost = item.quantity * unitCost;
      saleCost += lineCost;
      saleTaxableFromLines += netExGst;

      final rate = item.gstRate ?? medById[item.medicineId]?.gstRate ?? 0;
      final g = gstAgg.putIfAbsent(rate, () => _GstAcc());
      g.lines++;
      g.taxable += item.taxableCents;
      g.tax += item.taxCents;
      g.gross += lineGross;

      final ms = medSalesAgg.putIfAbsent(item.medicineId, () => _MedSalesAcc());
      ms.units += item.quantity;
      ms.revenue += lineGross;
      ms.taxable += netExGst;
      ms.tax += item.taxCents;
      ms.cost += lineCost;
    }

    final effectiveTaxable = sale.taxableCents > 0
        ? sale.taxableCents
        : saleTaxableFromLines;
    final profit = effectiveTaxable - saleCost;

    periodGross += sale.totalCents;
    periodTaxable += effectiveTaxable;
    periodCogs += saleCost;

    final dKey = DateUtils.iso(DateUtils.startOfDay(sale.saleDate));
    final mKey =
        '${sale.saleDate.year}-${sale.saleDate.month.toString().padLeft(2, '0')}';
    final yKey = '${sale.saleDate.year}';
    for (final entry in [
      (dailyAgg, dKey),
      (monthlyAgg, mKey),
      (yearlyAgg, yKey),
    ]) {
      final acc = entry.$1.putIfAbsent(entry.$2, () => _PeriodAcc());
      acc.bills++;
      acc.subtotal += sale.subtotalCents;
      acc.discount += sale.discountCents;
      acc.taxable += effectiveTaxable;
      acc.tax += sale.taxCents;
      acc.total += sale.totalCents;
      acc.profit += profit;
    }

    final salePays = paymentsBySale[sale.id] ?? const <Payment>[];
    if (salePays.isEmpty && sale.paidCents > 0) {
      payCounts[SalePaymentModes.cash] =
          (payCounts[SalePaymentModes.cash] ?? 0) + 1;
      payAmounts[SalePaymentModes.cash] =
          (payAmounts[SalePaymentModes.cash] ?? 0) + sale.paidCents;
    } else {
      for (final p in salePays) {
        payCounts[p.mode] = (payCounts[p.mode] ?? 0) + 1;
        payAmounts[p.mode] = (payAmounts[p.mode] ?? 0) + p.amountCents;
      }
    }
    if (sale.dueCents > 0) {
      payCounts[SalePaymentModes.credit] =
          (payCounts[SalePaymentModes.credit] ?? 0) + 1;
      payAmounts[SalePaymentModes.credit] =
          (payAmounts[SalePaymentModes.credit] ?? 0) + sale.dueCents;
    }
  }

  List<SalesPeriodRow> toPeriodRows(Map<String, _PeriodAcc> map) {
    final keys = map.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final k in keys)
        SalesPeriodRow(
          label: k,
          billsCount: map[k]!.bills,
          subtotalCents: map[k]!.subtotal,
          discountCents: map[k]!.discount,
          taxableCents: map[k]!.taxable,
          taxCents: map[k]!.tax,
          totalCents: map[k]!.total,
          profitCents: map[k]!.profit,
        ),
    ];
  }

  final gstSummary = [
    for (final rate in gstAgg.keys.toList()..sort())
      GstSlabRow(
        gstRate: rate,
        lineCount: gstAgg[rate]!.lines,
        taxableCents: gstAgg[rate]!.taxable,
        taxCents: gstAgg[rate]!.tax,
        grossCents: gstAgg[rate]!.gross,
      ),
  ];

  final paymentSummary = [
    for (final mode in SalePaymentModes.all)
      PaymentMethodRow(
        mode: mode,
        label: mode == SalePaymentModes.credit
            ? 'Credit / Due'
            : SalePaymentModes.label(mode),
        count: payCounts[mode] ?? 0,
        amountCents: payAmounts[mode] ?? 0,
      ),
  ];

  final medicineSalesReport = [
    for (final e in medSalesAgg.entries)
      MedicineSales(
        name: medicineName[e.key] ?? 'Unknown medicine',
        revenueCents: e.value.revenue,
        units: e.value.units,
        taxableCents: e.value.taxable,
        taxCents: e.value.tax,
        costCents: e.value.cost,
      ),
  ]..sort((a, b) => b.revenueCents.compareTo(a.revenueCents));

  final purchaseReport = [
    for (final p in purchases)
      if (inFilterRange(p.invoiceDate))
        PurchaseReportRow(
          docNumber: p.docNumber,
          invoiceDate: p.invoiceDate,
          supplierName: supplierName[p.supplierId] ?? 'Unknown supplier',
          invoiceNo: p.invoiceNo,
          taxableCents: p.subtotalCents,
          taxCents: p.taxCents,
          totalCents: p.totalCents,
          paidCents: p.paidCents,
          dueCents: p.totalCents - p.paidCents,
        ),
  ]..sort((a, b) => b.invoiceDate.compareTo(a.invoiceDate));

  // --- Customer dues & Supplier outstanding ---------------------------------
  final salesByCust = <String, List<Sale>>{};
  for (final s in completedSales) {
    if (s.customerId != null) {
      salesByCust.putIfAbsent(s.customerId!, () => []).add(s);
    }
  }
  final returnsByCust = <String, int>{};
  for (final r in saleReturns) {
    if (r.customerId != null && r.refundMode == 'credit') {
      returnsByCust[r.customerId!] =
          (returnsByCust[r.customerId!] ?? 0) + r.totalCents;
    }
  }
  final custPayMap = <String, int>{};
  for (final p in customerPayments) {
    custPayMap[p.customerId] = (custPayMap[p.customerId] ?? 0) + p.amountCents;
  }
  final customerDues = <CustomerDueRow>[];
  for (final c in customers) {
    final cSales = salesByCust[c.id] ?? const <Sale>[];
    final billed = cSales.fold<int>(0, (s, x) => s + x.totalCents);
    final posPaid = cSales.fold<int>(0, (s, x) => s + x.paidCents);
    final outstanding =
        c.openingBalanceCents +
        billed -
        posPaid -
        (returnsByCust[c.id] ?? 0) -
        (custPayMap[c.id] ?? 0);
    if (outstanding > 0) {
      customerDues.add(
        CustomerDueRow(
          customerId: c.id,
          name: c.name,
          phone: c.phone,
          billsCount: cSales.length,
          totalBilledCents: billed,
          outstandingCents: outstanding,
        ),
      );
    }
  }
  customerDues.sort((a, b) => b.outstandingCents.compareTo(a.outstandingCents));

  final purchBySup = <String, int>{};
  for (final p in purchases) {
    purchBySup[p.supplierId] = (purchBySup[p.supplierId] ?? 0) + p.totalCents;
  }
  final payBySup = <String, int>{};
  for (final p in supplierPayments) {
    payBySup[p.supplierId] = (payBySup[p.supplierId] ?? 0) + p.amountCents;
  }
  final retBySup = <String, int>{};
  for (final r in purchaseReturns) {
    retBySup[r.supplierId] = (retBySup[r.supplierId] ?? 0) + r.totalCents;
  }
  final supplierOutstandings = [
    for (final s in suppliers)
      SupplierOutstandingRow(
        supplierId: s.id,
        name: s.name,
        phone: s.phone,
        gstin: s.gstin,
        purchasesCents: purchBySup[s.id] ?? 0,
        paymentsCents: payBySup[s.id] ?? 0,
        returnsCents: retBySup[s.id] ?? 0,
        outstandingCents:
            s.openingBalanceCents +
            (purchBySup[s.id] ?? 0) -
            (payBySup[s.id] ?? 0) -
            (retBySup[s.id] ?? 0),
        creditLimitCents: s.creditLimitCents,
      ),
  ]..sort((a, b) => b.outstandingCents.compareTo(a.outstandingCents));

  // --- Inventory health & stock reports -------------------------------------
  var inStock = 0, lowStock = 0, outOfStock = 0;
  var usable = 0, expired = 0, stockValue = 0;
  var exp = 0, within30 = 0, within60 = 0, within90 = 0, later = 0;

  final currentStockReport = <CurrentStockRow>[];
  final expiryReport = <ExpiryReportRow>[];
  final expiredStockReport = <ExpiryReportRow>[];
  final batchInfo = <String, (String medName, String batchNo)>{};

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

    var itemExpired = 0;
    var itemCostVal = 0;
    for (final batch in item.batches) {
      batchInfo[batch.id] = (item.medicine.name, batch.batchNumber);
      final unitCost =
          batch.purchasePriceCents ?? item.medicine.purchasePriceCents ?? 0;

      if (isBatchExpired(batch.expiryDate)) {
        expired += batch.quantity;
        itemExpired += batch.quantity;
        exp++;
        if (batch.quantity > 0 && batch.expiryDate != null) {
          final delta = DateUtils.startOfDay(
            batch.expiryDate!,
          ).difference(today).inDays;
          expiredStockReport.add(
            ExpiryReportRow(
              medicineName: item.medicine.name,
              batchNumber: batch.batchNumber,
              expiryDate: batch.expiryDate!,
              daysDelta: delta,
              quantity: batch.quantity,
              costValueCents: unitCost * batch.quantity,
            ),
          );
        }
        continue;
      }

      itemCostVal += unitCost * batch.quantity;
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
      if (days <= 90 && batch.quantity > 0) {
        expiryReport.add(
          ExpiryReportRow(
            medicineName: item.medicine.name,
            batchNumber: batch.batchNumber,
            expiryDate: expiry,
            daysDelta: days,
            quantity: batch.quantity,
            costValueCents: unitCost * batch.quantity,
          ),
        );
      }
    }

    currentStockReport.add(
      CurrentStockRow(
        medicineName: item.medicine.name,
        category: item.medicine.category,
        rack: item.medicine.rackLocation,
        batchCount: item.batches.length,
        usableUnits: item.usableUnits,
        expiredUnits: itemExpired,
        costValueCents: itemCostVal,
        retailValueCents: item.usableUnits * item.medicine.sellPriceCents,
      ),
    );
  }

  currentStockReport.sort((a, b) => a.medicineName.compareTo(b.medicineName));
  expiryReport.sort((a, b) => a.daysDelta.compareTo(b.daysDelta));
  expiredStockReport.sort((a, b) => a.daysDelta.compareTo(b.daysDelta));

  final lowStockReport = [
    for (final a in LowStockService.alertsForItems(inventoryItems))
      LowStockReportRow(
        medicineName: a.medicine.name,
        usableUnits: a.usableUnits,
        minStockLevel: a.minStockLevel,
        shortfall: a.shortfall,
      ),
  ];

  // --- adjustments ----------------------------------------------------------
  final adjustmentCounts = <String, int>{};
  final adjustmentHistory = <StockAdjustmentRow>[];
  for (final adjustment in adjustments) {
    final label =
        StockAdjustmentReason.fromDbValue(adjustment.reason)?.label ??
        adjustment.reason;
    adjustmentCounts[label] = (adjustmentCounts[label] ?? 0) + 1;
    if (inFilterRange(adjustment.createdAt)) {
      final info = batchInfo[adjustment.batchId];
      adjustmentHistory.add(
        StockAdjustmentRow(
          date: adjustment.createdAt,
          medicineName: info?.$1 ?? 'Unknown medicine',
          batchNumber: info?.$2 ?? adjustment.batchId,
          reason: label,
          quantityDelta: adjustment.quantity,
          note: adjustment.note,
        ),
      );
    }
  }
  adjustmentHistory.sort((a, b) => b.date.compareTo(a.date));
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
    rangeFrom: filterFrom,
    rangeTo: filterTo,
    dailySalesReport: toPeriodRows(dailyAgg),
    monthlySalesReport: toPeriodRows(monthlyAgg),
    yearlySalesReport: toPeriodRows(yearlyAgg),
    purchaseReport: purchaseReport,
    periodGrossSalesCents: periodGross,
    periodTaxableSalesCents: periodTaxable,
    periodCogsCents: periodCogs,
    periodGrossProfitCents: periodTaxable - periodCogs,
    gstSummary: gstSummary,
    paymentSummary: paymentSummary,
    customerDues: customerDues,
    supplierOutstandings: supplierOutstandings,
    currentStockReport: currentStockReport,
    lowStockReport: lowStockReport,
    expiryReport: expiryReport,
    expiredStockReport: expiredStockReport,
    adjustmentHistoryReport: adjustmentHistory,
    medicineSalesReport: medicineSalesReport,
    branchSummary: branchSummary,
    selectedBranchId: branchId,
  );
}

class _PeriodAcc {
  int bills = 0;
  int subtotal = 0;
  int discount = 0;
  int taxable = 0;
  int tax = 0;
  int total = 0;
  int profit = 0;
}

class _GstAcc {
  int lines = 0;
  int taxable = 0;
  int tax = 0;
  int gross = 0;
}

class _MedSalesAcc {
  int units = 0;
  int revenue = 0;
  int taxable = 0;
  int tax = 0;
  int cost = 0;
}

/// Reads sales/purchases/inventory/customers/suppliers and aggregates them.
class ReportsRepository {
  ReportsRepository(
    this._sales,
    this._inventory,
    this._customers, {
    this._db,
  });

  final SaleRepository _sales;
  final InventoryRepository _inventory;
  final dynamic _customers;
  final AppDatabase? _db;

  Future<ReportsData> getAnalytics({
    DateTime? from,
    DateTime? to,
    String? branchId,
  }) async {
    final sales = await _sales.getAll();
    final items = await _sales.getAllItems();
    final inv = await _inventory.getInventoryItems();
    final customers = await (_customers.getAll() as Future<List<Customer>>);
    final adjustments = await _inventory.getAdjustments();

    final purchases = _db == null
        ? const <Purchase>[]
        : await _db.select(_db.purchases).get();
    final suppliers = _db == null
        ? const <Supplier>[]
        : await _db.select(_db.suppliers).get();
    final supplierPayments = _db == null
        ? const <SupplierPayment>[]
        : await _db.select(_db.supplierPayments).get();
    final purchaseReturns = _db == null
        ? const <PurchaseReturn>[]
        : await _db.select(_db.purchaseReturns).get();
    final payments = _db == null
        ? const <Payment>[]
        : await _db.select(_db.payments).get();
    final saleReturns = _db == null
        ? const <SaleReturn>[]
        : await _db.select(_db.saleReturns).get();
    final customerPayments = _db == null
        ? const <CustomerPayment>[]
        : await _db.select(_db.customerPayments).get();
    final branches = _db == null
        ? const <Branch>[]
        : await _db.select(_db.branches).get();

    return buildReportsData(
      sales: sales,
      saleItems: items,
      inventoryItems: inv,
      customers: customers,
      adjustments: adjustments,
      purchases: purchases,
      suppliers: suppliers,
      supplierPayments: supplierPayments,
      purchaseReturns: purchaseReturns,
      payments: payments,
      saleReturns: saleReturns,
      customerPayments: customerPayments,
      branches: branches,
      branchId: branchId,
      from: from,
      to: to,
    );
  }
}
