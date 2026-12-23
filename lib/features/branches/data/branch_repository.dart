import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/data/document_number_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/features/branches/domain/branch_scope.dart';
import 'package:autopharma/features/employees/data/activity_logger.dart';
import 'package:autopharma/features/inventory/data/inventory_repository.dart';
import 'package:autopharma/features/inventory/domain/inventory_rules.dart';

class BranchTransferLineInput {
  const BranchTransferLineInput({
    required this.sourceBatchId,
    required this.quantity,
  });

  final String sourceBatchId;
  final int quantity;
}

class StockTransferWithDetails {
  const StockTransferWithDetails({
    required this.transfer,
    required this.items,
    required this.fromBranchName,
    required this.toBranchName,
    required this.medicineNames,
  });

  final StockTransfer transfer;
  final List<StockTransferItem> items;
  final String fromBranchName;
  final String toBranchName;
  final Map<String, String> medicineNames;

  int get totalUnits => items.fold<int>(0, (s, i) => s + i.quantity);
}

class BranchMetrics {
  const BranchMetrics({
    required this.branch,
    required this.usableUnits,
    required this.stockValueCents,
    required this.billsCount,
    required this.revenueCents,
  });

  final Branch branch;
  final int usableUnits;
  final int stockValueCents;
  final int billsCount;
  final int revenueCents;
}

abstract class BranchRepository {
  Future<Branch> seedDefaultBranchIfEmpty();
  Future<List<Branch>> getAll({bool activeOnly = false});
  Future<Branch?> getById(String id);

  Future<Branch> createBranch({
    required String name,
    required String code,
    String? address,
    String? phone,
    String? gstin,
    Employee? actor,
  });

  Future<Branch> updateBranch({
    required String id,
    required String name,
    required String code,
    String? address,
    String? phone,
    String? gstin,
    bool? isActive,
    Employee? actor,
  });

  Future<void> setActive(String id, bool isActive, {Employee? actor});

  Future<StockTransfer> transferStock({
    required String fromBranchId,
    required String toBranchId,
    required List<BranchTransferLineInput> lines,
    String? notes,
    Employee? actor,
  });

  Future<List<StockTransferWithDetails>> getTransfers({String? branchId});
  Future<List<BranchMetrics>> getBranchMetrics();
}

class BranchRepositoryImpl implements BranchRepository {
  BranchRepositoryImpl(this._db, this._inventory);

  final AppDatabase _db;
  final InventoryRepositoryImpl _inventory;
  static const _uuid = Uuid();
  late final _docNumbers = DocumentNumberService(_db);

  @override
  Future<Branch> seedDefaultBranchIfEmpty() async {
    final existing = await getAll();
    if (existing.isNotEmpty) {
      return existing.firstWhere(
        (b) => b.isDefault && b.isActive,
        orElse: () => existing.firstWhere(
          (b) => b.isActive,
          orElse: () => existing.first,
        ),
      );
    }
    final now = DateTime.now();
    await _db.into(_db.branches).insert(
      BranchesCompanion.insert(
        id: BranchConstants.mainBranchId,
        name: BranchConstants.mainBranchName,
        code: BranchConstants.mainBranchCode,
        isDefault: const Value(true),
        isActive: const Value(true),
        createdAt: Value(now),
        updatedAt: Value(now),
      ),
    );
    return (await getById(BranchConstants.mainBranchId))!;
  }

  @override
  Future<List<Branch>> getAll({bool activeOnly = false}) async {
    final query = _db.select(_db.branches);
    if (activeOnly) {
      query.where((b) => b.isActive.equals(true));
    }
    final rows = await query.get();
    rows.sort((a, b) {
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return rows;
  }

  @override
  Future<Branch?> getById(String id) => (_db.select(
    _db.branches,
  )..where((b) => b.id.equals(id))).getSingleOrNull();

  @override
  Future<Branch> createBranch({
    required String name,
    required String code,
    String? address,
    String? phone,
    String? gstin,
    Employee? actor,
  }) async {
    final trimmedName = name.trim();
    final normCode = code.trim().toUpperCase();
    if (trimmedName.isEmpty) {
      throw ValidationException('Branch name is required');
    }
    if (normCode.length < 2 || !RegExp(r'^[A-Z0-9_-]+$').hasMatch(normCode)) {
      throw ValidationException(
        'Branch code must be at least 2 alphanumeric characters',
      );
    }
    final dup = await (_db.select(
      _db.branches,
    )..where((b) => b.code.equals(normCode))).getSingleOrNull();
    if (dup != null) {
      throw ValidationException('Branch code "$normCode" is already in use');
    }

    final id = _uuid.v4();
    final now = DateTime.now();
    await _db.transaction(() async {
      await _db.into(_db.branches).insert(
        BranchesCompanion.insert(
          id: id,
          name: trimmedName,
          code: normCode,
          address: Value(_clean(address)),
          phone: Value(_clean(phone)),
          gstin: Value(_clean(gstin)),
          isDefault: const Value(false),
          isActive: const Value(true),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );
      await ActivityLogger.record(
        _db,
        actor: actor,
        action: 'branch.created',
        entityType: 'inventory',
        entityId: id,
        summary: 'Created branch $trimmedName ($normCode)',
      );
    });
    return (await getById(id))!;
  }

  @override
  Future<Branch> updateBranch({
    required String id,
    required String name,
    required String code,
    String? address,
    String? phone,
    String? gstin,
    bool? isActive,
    Employee? actor,
  }) async {
    final existing = await getById(id);
    if (existing == null) throw DatabaseException('Branch not found');
    final trimmedName = name.trim();
    final normCode = code.trim().toUpperCase();
    if (trimmedName.isEmpty) {
      throw ValidationException('Branch name is required');
    }
    if (normCode.length < 2 || !RegExp(r'^[A-Z0-9_-]+$').hasMatch(normCode)) {
      throw ValidationException(
        'Branch code must be at least 2 alphanumeric characters',
      );
    }
    final dup = await (_db.select(
      _db.branches,
    )..where((b) => b.code.equals(normCode))).getSingleOrNull();
    if (dup != null && dup.id != id) {
      throw ValidationException('Branch code "$normCode" is already in use');
    }
    final targetActive = isActive ?? existing.isActive;
    if (existing.isDefault && !targetActive) {
      throw ValidationException('The default main branch cannot be deactivated');
    }

    await _db.transaction(() async {
      await (_db.update(_db.branches)..where((b) => b.id.equals(id))).write(
        BranchesCompanion(
          name: Value(trimmedName),
          code: Value(normCode),
          address: Value(_clean(address)),
          phone: Value(_clean(phone)),
          gstin: Value(_clean(gstin)),
          isActive: Value(targetActive),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await ActivityLogger.record(
        _db,
        actor: actor,
        action: 'branch.updated',
        entityType: 'inventory',
        entityId: id,
        summary: 'Updated branch $trimmedName ($normCode)',
      );
    });
    return (await getById(id))!;
  }

  @override
  Future<void> setActive(String id, bool isActive, {Employee? actor}) async {
    final existing = await getById(id);
    if (existing == null) throw DatabaseException('Branch not found');
    if (existing.isDefault && !isActive) {
      throw ValidationException('The default main branch cannot be deactivated');
    }
    await (_db.update(_db.branches)..where((b) => b.id.equals(id))).write(
      BranchesCompanion(
        isActive: Value(isActive),
        updatedAt: Value(DateTime.now()),
      ),
    );
    await ActivityLogger.record(
      _db,
      actor: actor,
      action: isActive ? 'branch.activated' : 'branch.deactivated',
      entityType: 'inventory',
      entityId: id,
      summary: '${isActive ? 'Activated' : 'Deactivated'} branch ${existing.name}',
    );
  }

  @override
  Future<StockTransfer> transferStock({
    required String fromBranchId,
    required String toBranchId,
    required List<BranchTransferLineInput> lines,
    String? notes,
    Employee? actor,
  }) async {
    await seedDefaultBranchIfEmpty();
    if (fromBranchId == toBranchId) {
      throw ValidationException(
        'Source and destination branches must be different',
      );
    }
    if (lines.isEmpty) {
      throw ValidationException('Select at least one batch to transfer');
    }
    final fromBranch = await getById(fromBranchId);
    final toBranch = await getById(toBranchId);
    if (fromBranch == null || !fromBranch.isActive) {
      throw ValidationException('Source branch is invalid or inactive');
    }
    if (toBranch == null || !toBranch.isActive) {
      throw ValidationException('Destination branch is invalid or inactive');
    }

    final docNumber = await _docNumbers.nextDocumentNumber(
      docType: 'transfer',
      prefix: 'TRF',
    );
    final transferId = _uuid.v4();
    final now = DateTime.now();

    return _db.transaction(() async {
      await _db.into(_db.stockTransfers).insert(
        StockTransfer(
          id: transferId,
          transferNumber: docNumber,
          fromBranchId: fromBranchId,
          toBranchId: toBranchId,
          status: 'completed',
          notes: _clean(notes),
          employeeId: actor?.id,
          employeeName: actor?.name,
          transferDate: now,
          createdAt: now,
        ),
      );

      var totalUnits = 0;
      for (final line in lines) {
        if (line.quantity <= 0) {
          throw ValidationException('Transfer quantity must be positive');
        }
        final sourceBatch = await (_db.select(
          _db.inventoryBatch,
        )..where((b) => b.id.equals(line.sourceBatchId))).getSingleOrNull();
        if (sourceBatch == null) {
          throw DatabaseException('Source batch not found');
        }
        if (BranchConstants.resolve(sourceBatch.branchId) != fromBranchId) {
          throw ValidationException(
            'Batch ${sourceBatch.batchNumber} does not belong to ${fromBranch.name}',
          );
        }
        if (isBatchExpired(sourceBatch.expiryDate)) {
          throw ValidationException(
            'Expired batch ${sourceBatch.batchNumber} cannot be transferred',
          );
        }
        if (sourceBatch.quantity < line.quantity) {
          throw ValidationException(
            'Batch ${sourceBatch.batchNumber} has only ${sourceBatch.quantity} units available',
          );
        }

        // Deduct from source batch.
        await _db.update(_db.inventoryBatch).replace(
          sourceBatch.copyWith(
            quantity: sourceBatch.quantity - line.quantity,
            updatedAt: now,
          ),
        );
        await _db.into(_db.stockMovements).insert(
          StockMovement(
            id: _uuid.v4(),
            branchId: fromBranchId,
            batchId: sourceBatch.id,
            medicineId: sourceBatch.medicineId,
            type: StockMovementTypes.transfer,
            quantity: -line.quantity,
            referenceId: transferId,
            note: 'Transferred to ${toBranch.name} ($docNumber)',
            createdAt: now,
          ),
        );

        // Merge into existing batch in destination branch or create a new batch.
        final destCandidates = await (_db.select(_db.inventoryBatch)
              ..where(
                (b) =>
                    b.medicineId.equals(sourceBatch.medicineId) &
                    b.batchNumber.equals(sourceBatch.batchNumber),
              ))
            .get();
        final destExisting = destCandidates
            .where((b) => BranchConstants.resolve(b.branchId) == toBranchId)
            .firstOrNull;

        final String destBatchId;
        if (destExisting != null) {
          destBatchId = destExisting.id;
          await _db.update(_db.inventoryBatch).replace(
            destExisting.copyWith(
              quantity: destExisting.quantity + line.quantity,
              purchasePriceCents: Value(
                destExisting.purchasePriceCents ??
                    sourceBatch.purchasePriceCents,
              ),
              sellingPriceCents: Value(
                destExisting.sellingPriceCents ??
                    sourceBatch.sellingPriceCents,
              ),
              expiryDate: Value(
                destExisting.expiryDate ?? sourceBatch.expiryDate,
              ),
              manufacturingDate: Value(
                destExisting.manufacturingDate ??
                    sourceBatch.manufacturingDate,
              ),
              updatedAt: now,
            ),
          );
        } else {
          destBatchId = _uuid.v4();
          await _db.into(_db.inventoryBatch).insert(
            InventoryBatchData(
              id: destBatchId,
              branchId: toBranchId,
              medicineId: sourceBatch.medicineId,
              batchNumber: sourceBatch.batchNumber,
              quantity: line.quantity,
              purchasePriceCents: sourceBatch.purchasePriceCents,
              sellingPriceCents: sourceBatch.sellingPriceCents,
              manufacturingDate: sourceBatch.manufacturingDate,
              expiryDate: sourceBatch.expiryDate,
              createdAt: now,
              updatedAt: now,
            ),
          );
        }

        await _db.into(_db.stockMovements).insert(
          StockMovement(
            id: _uuid.v4(),
            branchId: toBranchId,
            batchId: destBatchId,
            medicineId: sourceBatch.medicineId,
            type: StockMovementTypes.transfer,
            quantity: line.quantity,
            referenceId: transferId,
            note: 'Received from ${fromBranch.name} ($docNumber)',
            createdAt: now,
          ),
        );

        await _db.into(_db.stockTransferItems).insert(
          StockTransferItem(
            id: _uuid.v4(),
            transferId: transferId,
            medicineId: sourceBatch.medicineId,
            sourceBatchId: sourceBatch.id,
            destBatchId: destBatchId,
            batchNumber: sourceBatch.batchNumber,
            quantity: line.quantity,
            purchasePriceCents: sourceBatch.purchasePriceCents,
            sellingPriceCents: sourceBatch.sellingPriceCents,
            expiryDate: sourceBatch.expiryDate,
          ),
        );

        final med = await (_db.select(
          _db.medicines,
        )..where((m) => m.id.equals(sourceBatch.medicineId))).getSingleOrNull();
        if (med != null) await _inventory.syncMedicineStock(med);
        totalUnits += line.quantity;
      }

      await ActivityLogger.record(
        _db,
        actor: actor,
        action: 'branch.transfer',
        entityType: 'inventory',
        entityId: transferId,
        summary:
            'Transferred $totalUnits unit(s) from ${fromBranch.name} to ${toBranch.name} ($docNumber)',
        details: _clean(notes),
      );

      return (_db.select(
        _db.stockTransfers,
      )..where((t) => t.id.equals(transferId))).getSingle();
    });
  }

  @override
  Future<List<StockTransferWithDetails>> getTransfers({String? branchId}) async {
    final transfers = await (_db.select(
      _db.stockTransfers,
    )..orderBy([(t) => OrderingTerm.desc(t.transferDate)])).get();
    final filtered = branchId == null
        ? transfers
        : transfers
              .where(
                (t) =>
                    t.fromBranchId == branchId || t.toBranchId == branchId,
              )
              .toList();
    if (filtered.isEmpty) return const [];

    final allItems = await _db.select(_db.stockTransferItems).get();
    final itemsByTransfer = <String, List<StockTransferItem>>{};
    for (final item in allItems) {
      itemsByTransfer.putIfAbsent(item.transferId, () => []).add(item);
    }
    final branches = await getAll();
    final branchNames = {for (final b in branches) b.id: b.name};
    final meds = await _db.select(_db.medicines).get();
    final medNames = {for (final m in meds) m.id: m.name};

    return [
      for (final t in filtered)
        StockTransferWithDetails(
          transfer: t,
          items: itemsByTransfer[t.id] ?? const [],
          fromBranchName: branchNames[t.fromBranchId] ?? t.fromBranchId,
          toBranchName: branchNames[t.toBranchId] ?? t.toBranchId,
          medicineNames: medNames,
        ),
    ];
  }

  @override
  Future<List<BranchMetrics>> getBranchMetrics() async {
    await seedDefaultBranchIfEmpty();
    final branches = await getAll();
    final batches = await _db.select(_db.inventoryBatch).get();
    final meds = await _db.select(_db.medicines).get();
    final medById = {for (final m in meds) m.id: m};
    final sales = await _db.select(_db.sales).get();

    final unitsByBranch = <String, int>{};
    final valByBranch = <String, int>{};
    for (final b in batches) {
      final bid = BranchConstants.resolve(b.branchId);
      final usable = usableQuantity(b);
      if (usable <= 0) continue;
      unitsByBranch[bid] = (unitsByBranch[bid] ?? 0) + usable;
      final cost =
          b.purchasePriceCents ?? medById[b.medicineId]?.purchasePriceCents ?? 0;
      valByBranch[bid] = (valByBranch[bid] ?? 0) + (usable * cost);
    }

    final billsByBranch = <String, int>{};
    final revByBranch = <String, int>{};
    for (final s in sales) {
      if (s.status != 'completed') continue;
      final bid = BranchConstants.resolve(s.branchId);
      billsByBranch[bid] = (billsByBranch[bid] ?? 0) + 1;
      revByBranch[bid] = (revByBranch[bid] ?? 0) + s.totalCents;
    }

    return [
      for (final b in branches)
        BranchMetrics(
          branch: b,
          usableUnits: unitsByBranch[b.id] ?? 0,
          stockValueCents: valByBranch[b.id] ?? 0,
          billsCount: billsByBranch[b.id] ?? 0,
          revenueCents: revByBranch[b.id] ?? 0,
        ),
    ];
  }

  String? _clean(String? s) {
    if (s == null) return null;
    final t = s.trim();
    return t.isEmpty ? null : t;
  }
}
