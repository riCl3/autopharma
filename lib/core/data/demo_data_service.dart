import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/inventory/data/demo_sales_seed.dart';
import 'package:autopharma/features/inventory/data/inventory_seed.dart';
import 'package:autopharma/features/purchases/data/purchases_seed.dart';
import 'package:autopharma/features/suppliers/data/suppliers_seed.dart';

/// Single entry point for demo data (plan F6): [seedIfEmpty] is the
/// fresh-install path used by the dashboard; [reset] clears every table
/// in FK-safe order and reseeds deterministically, so tests and the
/// (future) dev-only reset action share one implementation.
class DemoDataService {
  DemoDataService(this._db);

  final AppDatabase _db;

  /// Seeds catalogue + demo sales when the database is empty (no-op
  /// afterwards). Each seed function keeps its own empty-check.
  Future<void> seedIfEmpty() async {
    await seedInventoryIfEmpty(_db);
    await seedDemoSalesIfEmpty(_db);
    await seedSuppliersIfEmpty(_db);
    await seedPurchasesIfEmpty(_db);
  }

  /// Clears all tables (children first) and reseeds. Idempotent: calling
  /// it twice yields the same deterministic dataset.
  Future<void> reset() async {
    await _db.transaction(() async {
      await _db.delete(_db.prescriptions).go();
      await _db.delete(_db.saleReturnItems).go();
      await _db.delete(_db.saleReturns).go();
      await _db.delete(_db.payments).go();
      await _db.delete(_db.heldBills).go();
      await _db.delete(_db.saleItems).go();
      await _db.delete(_db.sales).go();
      await _db.delete(_db.purchaseReturnItems).go();
      await _db.delete(_db.purchaseReturns).go();
      await _db.delete(_db.purchaseOrderItems).go();
      await _db.delete(_db.purchaseOrders).go();
      await _db.delete(_db.purchaseItems).go();
      await _db.delete(_db.purchases).go();
      await _db.delete(_db.stockCountLines).go();
      await _db.delete(_db.supplierPayments).go();
      await _db.delete(_db.suppliers).go();
      await _db.delete(_db.stockCounts).go();
      await _db.delete(_db.stockMovements).go();
      await _db.delete(_db.stockAdjustments).go();
      await _db.delete(_db.inventoryBatch).go();
      await _db.delete(_db.documentSequences).go();
      await _db.delete(_db.medicines).go();
      await _db.delete(_db.customerPayments).go();
      await _db.delete(_db.customers).go();
    });
    await seedIfEmpty();
  }
}
