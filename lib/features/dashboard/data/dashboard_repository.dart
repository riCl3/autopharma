import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/utils/date_utils.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/customers/data/customer_repository.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/data/medicine_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';
import 'package:autopharma/features/inventory/domain/low_stock_service.dart';
import 'package:autopharma/features/purchases/data/purchase_repository.dart';
import 'package:autopharma/features/sales/data/sale_repository.dart';

/// Today's collection breakdown by payment mode (§1).
class PaymentCollectionSummary {
  const PaymentCollectionSummary({
    this.cashCents = 0,
    this.upiCents = 0,
    this.cardCents = 0,
    this.creditCents = 0,
  });

  final int cashCents;
  final int upiCents;
  final int cardCents;
  final int creditCents;

  int get totalCents => cashCents + upiCents + cardCents + creditCents;
}

/// Aggregated snapshot for the dashboard. Reads across repositories.
class DashboardRepository {
  final MedicineRepository _medRepo;
  final SaleRepository _saleRepo;
  final InventoryRepository _inventoryRepo;
  final PurchaseRepository? _purchaseRepo;
  final CustomerRepository? _customerRepo;
  final AppDatabase? _db;

  DashboardRepository(
    this._medRepo,
    this._saleRepo,
    this._inventoryRepo, {
    this._purchaseRepo,
    this._customerRepo,
    this._db,
  });

  Future<DashboardStats> getStats({String? branchId}) async {
    final meds = await _medRepo.getAll();
    final medById = {for (final m in meds) m.id: m};
    final allSales = await _saleRepo.getAll(branchId: branchId);
    final sales = allSales.where((s) => s.status == 'completed').toList();

    // Shared low-stock implementation (plan B7): usable stock vs minimum.
    final items = await _inventoryRepo.getInventoryItems(branchId: branchId);
    final lowStock = LowStockService.alertsForItems(
      items,
    ).map((a) => a.medicine).toList();

    var nearExpiryCount = 0;
    var expiredBatchCount = 0;
    final batchById = <String, InventoryBatchData>{};
    for (final item in items) {
      for (final batch in item.batches) {
        batchById[batch.id] = batch;
        if (batch.quantity <= 0) continue;
        if (isBatchExpired(batch.expiryDate)) {
          expiredBatchCount++;
        } else if (isNearExpiry(batch, withinDays: 30)) {
          nearExpiryCount++;
        }
      }
    }

    final today = DateTime.now();
    final todaySales = sales
        .where((s) => DateUtils.isSameDay(s.saleDate, today))
        .toList();
    final todaySaleIds = {for (final s in todaySales) s.id};

    final totalRevenue = sales.fold(0, (sum, s) => sum + s.totalCents);
    final todayRevenue = todaySales.fold(0, (sum, s) => sum + s.totalCents);

    // Today's estimated gross profit from SaleItems.
    var todayGrossProfit = 0;
    if (todaySaleIds.isNotEmpty) {
      final allItems = await _saleRepo.getAllItems();
      for (final item in allItems) {
        if (!todaySaleIds.contains(item.saleId)) continue;
        final netRevenue = item.taxableCents > 0
            ? item.taxableCents
            : item.lineTotalCents;
        final unitCost =
            item.costCents ??
            (item.batchId != null
                ? batchById[item.batchId]?.purchasePriceCents
                : null) ??
            medById[item.medicineId]?.purchasePriceCents ??
            0;
        todayGrossProfit += netRevenue - (item.quantity * unitCost);
      }
    }

    // Today's Cash / UPI / Card / Credit collection breakdown.
    var cash = 0, upi = 0, card = 0, credit = 0;
    for (final sale in todaySales) {
      final payments = await _saleRepo.getPayments(sale.id);
      if (payments.isEmpty && sale.paidCents > 0) {
        cash += sale.paidCents;
      } else {
        for (final p in payments) {
          switch (p.mode) {
            case SalePaymentModes.cash:
              cash += p.amountCents;
            case SalePaymentModes.upi:
              upi += p.amountCents;
            case SalePaymentModes.card:
              card += p.amountCents;
            case SalePaymentModes.credit:
              credit += p.amountCents;
          }
        }
      }
      credit += sale.dueCents;
    }

    // Today's purchases & pending supplier payments.
    var todayPurchasesCents = 0;
    var todayPurchasesCount = 0;
    var pendingSupplierCount = 0;
    var pendingSupplierCents = 0;
    if (_purchaseRepo != null) {
      final purchases = await _purchaseRepo.getPurchases(branchId: branchId);
      final todayPurchases = purchases.where(
        (p) => DateUtils.isSameDay(p.invoiceDate, today),
      );
      todayPurchasesCount = todayPurchases.length;
      todayPurchasesCents = todayPurchases.fold(
        0,
        (sum, p) => sum + p.totalCents,
      );
      final pending = await _purchaseRepo.getPendingPurchases();
      final filteredPending = branchId == null
          ? pending
          : pending
                .where(
                  (p) =>
                      BranchConstants.resolve(p.purchase.branchId) == branchId,
                )
                .toList();
      pendingSupplierCount = filteredPending.length;
      pendingSupplierCents = filteredPending.fold(
        0,
        (sum, p) => sum + p.dueCents,
      );
    }

    // Pending customer dues.
    var pendingCustomerCount = 0;
    var pendingCustomerCents = 0;
    if (_customerRepo != null) {
      final customers = await _customerRepo.getAll();
      if (_db != null && customers.isNotEmpty) {
        final saleReturns = await _db.select(_db.saleReturns).get();
        final custPayments = await _db.select(_db.customerPayments).get();

        final salesByCust = <String, List<Sale>>{};
        for (final s in sales) {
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
        final paymentsByCust = <String, int>{};
        for (final p in custPayments) {
          paymentsByCust[p.customerId] =
              (paymentsByCust[p.customerId] ?? 0) + p.amountCents;
        }
        for (final c in customers) {
          final cSales = salesByCust[c.id] ?? const <Sale>[];
          final billed = cSales.fold<int>(0, (s, x) => s + x.totalCents);
          final posPaid = cSales.fold<int>(0, (s, x) => s + x.paidCents);
          final out =
              c.openingBalanceCents +
              billed -
              posPaid -
              (returnsByCust[c.id] ?? 0) -
              (paymentsByCust[c.id] ?? 0);
          if (out > 0) {
            pendingCustomerCount++;
            pendingCustomerCents += out;
          }
        }
      }
    }

    return DashboardStats(
      totalMedicines: meds.length,
      lowStockCount: lowStock.length,
      lowStockMedicines: lowStock,
      totalSalesCount: sales.length,
      todaySalesCount: todaySales.length,
      totalRevenueCents: totalRevenue,
      todayRevenueCents: todayRevenue,
      todayPurchasesCents: todayPurchasesCents,
      todayPurchasesCount: todayPurchasesCount,
      todayGrossProfitCents: todayGrossProfit,
      todayCollection: PaymentCollectionSummary(
        cashCents: cash,
        upiCents: upi,
        cardCents: card,
        creditCents: credit,
      ),
      nearExpiryCount: nearExpiryCount,
      expiredBatchCount: expiredBatchCount,
      pendingCustomerDuesCount: pendingCustomerCount,
      pendingCustomerDuesCents: pendingCustomerCents,
      pendingSupplierPaymentsCount: pendingSupplierCount,
      pendingSupplierPaymentsCents: pendingSupplierCents,
      recentSales: sales.take(5).toList(),
    );
  }

  /// Daily revenue for the last [days] days (oldest first).
  Future<List<DailySale>> getDailySales({int days = 7, String? branchId}) async {
    final sales = (await _saleRepo.getAll(branchId: branchId)).where(
      (s) => s.status == 'completed',
    );
    final now = DateTime.now();
    final map = <String, int>{};
    for (var i = days - 1; i >= 0; i--) {
      final d = DateUtils.startOfDay(now.subtract(Duration(days: i)));
      map[DateUtils.iso(d)] = 0;
    }
    for (final s in sales) {
      final key = DateUtils.iso(DateUtils.startOfDay(s.saleDate));
      if (map.containsKey(key)) {
        map[key] = (map[key] ?? 0) + s.totalCents;
      }
    }
    return map.entries
        .map((e) => DailySale(date: DateTime.parse(e.key), cents: e.value))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }
}

class DashboardStats {
  final int totalMedicines;
  final int lowStockCount;

  /// Medicines at/below threshold, emptiest first (for the attention list).
  final List<Medicine> lowStockMedicines;
  final int totalSalesCount;
  final int todaySalesCount;
  final int totalRevenueCents;
  final int todayRevenueCents;

  final int todayPurchasesCents;
  final int todayPurchasesCount;
  final int todayGrossProfitCents;
  final PaymentCollectionSummary todayCollection;
  final int nearExpiryCount;
  final int expiredBatchCount;
  final int pendingCustomerDuesCount;
  final int pendingCustomerDuesCents;
  final int pendingSupplierPaymentsCount;
  final int pendingSupplierPaymentsCents;

  /// Most recent sales, newest first (repository returns them sorted desc).
  final List<Sale> recentSales;

  DashboardStats({
    required this.totalMedicines,
    required this.lowStockCount,
    required this.lowStockMedicines,
    required this.totalSalesCount,
    required this.todaySalesCount,
    required this.totalRevenueCents,
    required this.todayRevenueCents,
    this.todayPurchasesCents = 0,
    this.todayPurchasesCount = 0,
    this.todayGrossProfitCents = 0,
    this.todayCollection = const PaymentCollectionSummary(),
    this.nearExpiryCount = 0,
    this.expiredBatchCount = 0,
    this.pendingCustomerDuesCount = 0,
    this.pendingCustomerDuesCents = 0,
    this.pendingSupplierPaymentsCount = 0,
    this.pendingSupplierPaymentsCents = 0,
    required this.recentSales,
  });
}

class DailySale {
  final DateTime date;
  final int cents;
  DailySale({required this.date, required this.cents});
}
