import 'dart:math';

import 'package:drift/drift.dart';

import '../../models/product.dart';
import '../../models/product_costing.dart';
import '../storage/sqlite/business_sqlite_store.dart';
import '../storage/sqlite/ventio_drift_database.dart';
import 'batch_inventory_service.dart';

class UnifiedBatchPhase4ClosureResult {
  const UnifiedBatchPhase4ClosureResult({
    required this.closedAt,
    required this.cutoversBefore,
    required this.cutoversAfter,
    required this.productWarehousePairs,
    required this.legacyCostLayersRetained,
  });

  final DateTime closedAt;
  final int cutoversBefore;
  final int cutoversAfter;
  final int productWarehousePairs;
  final int legacyCostLayersRetained;

  int get cutoversCreated => max(0, cutoversAfter - cutoversBefore);
}

/// Phase 4 production cutover for Unified Batch inventory.
///
/// The closure is intentionally current-state based. Pre-cutover documents and
/// legacy FIFO layers remain readable historical evidence, but they are not a
/// second valuation source after this service succeeds.
class UnifiedBatchPhase4ClosureService {
  UnifiedBatchPhase4ClosureService(this._db);

  static const String closureMetaKey = 'unified_batch_phase4_closed_at';
  static const String closureStateMetaKey = 'unified_batch_phase4_state';
  static const String closureErrorMetaKey = 'unified_batch_phase4_error';
  static const String legacyLayerModeMetaKey =
      'unified_batch_legacy_cost_layers_mode';
  static const String costingSettingKey = 'inventory_costing_method_v1';

  final VentioDriftDatabase _db;

  Future<UnifiedBatchPhase4ClosureResult> close({
    required String storeId,
    required String branchId,
    required String deviceId,
    bool allowNegativeStock = false,
    bool alreadyInTransaction = false,
    DateTime? closedAt,
  }) async {
    final requestedAt = (closedAt ?? DateTime.now()).toUtc();
    final existingClosure = await _readMeta(closureMetaKey);
    final parsedExistingClosure = existingClosure == null
        ? null
        : DateTime.tryParse(existingClosure)?.toUtc();
    // The first successful Phase 4 close is the permanent safety boundary.
    // Never move it forward on later startups, otherwise a legacy write that
    // happened after the original cutover could become invisible to audits.
    final now = parsedExistingClosure ?? requestedAt;
    final nowText = now.toIso8601String();
    final normalizedStoreId = storeId.trim();
    if (normalizedStoreId.isEmpty) {
      throw StateError('Unified Batch Phase 4 requires a store identity.');
    }

    final products = await BusinessSqliteStore.readProducts(_db);
    final productById = <String, Product>{
      for (final product in products)
        if (!product.isDeleted && product.trackStock) product.id: product,
    };
    final costs = <String, ProductCost>{
      for (final cost in await BusinessSqliteStore.readProductCosts(_db))
        cost.productId: cost,
    };
    final cutoversBefore = await _countCutovers(normalizedStoreId);
    final legacyLayers = await _countLegacyLayers(normalizedStoreId);
    var scopedPairs = 0;

    Future<void> closeInTransaction() async {
      final inventoryRows = await _db.customSelect(
        r'''
        SELECT wi.product_id, wi.warehouse_id, wi.quantity
        FROM warehouse_inventory wi
        INNER JOIN products p ON p.id = wi.product_id
          AND p.deleted_at = '' AND p.track_stock = 1
        WHERE wi.store_id = ?
        ORDER BY wi.warehouse_id ASC, wi.product_id ASC
        ''',
        variables: <Variable<Object>>[
          Variable<String>(normalizedStoreId),
        ],
      ).get();

      final batchService = BatchInventoryService(_db);
      for (final row in inventoryRows) {
        final productId = row.data['product_id']?.toString() ?? '';
        final warehouseId = row.data['warehouse_id']?.toString() ?? '';
        final quantity = (row.data['quantity'] as num? ?? 0).toDouble();
        final product = productById[productId];
        if (product == null || warehouseId.trim().isEmpty) continue;
        if (quantity < -0.000001 && !allowNegativeStock) {
          throw StateError(
            'Unified Batch Phase 4 cannot close with negative warehouse stock for ${product.name} while negative stock is disabled.',
          );
        }
        scopedPairs += 1;
        final openingUnitCost = await _openingCost(
          product: product,
          warehouseId: warehouseId,
          storeId: normalizedStoreId,
          productCost: costs[product.id],
        );
        await batchService.ensureUnifiedCutoverInTransaction(
          product: product,
          warehouseId: warehouseId,
          openingUnitCost: openingUnitCost,
          cutoverAt: now,
          storeId: normalizedStoreId,
          branchId: branchId,
          deviceId: deviceId,
        );
      }

      await _assertUnifiedState(normalizedStoreId);
      await _lockRuntimeCostingToBatch(
        storeId: normalizedStoreId,
        branchId: branchId,
        deviceId: deviceId,
        at: now,
        repairAt: requestedAt,
      );
      await _writeMeta(closureMetaKey, nowText, nowText);
      await _writeMeta(closureStateMetaKey, 'completed', nowText);
      await _writeMeta(closureErrorMetaKey, '', nowText);
      await _writeMeta(legacyLayerModeMetaKey, 'read_only', nowText);
    }

    if (alreadyInTransaction) {
      await closeInTransaction();
    } else {
      await _db.transaction(closeInTransaction);
    }

    final cutoversAfter = await _countCutovers(normalizedStoreId);
    return UnifiedBatchPhase4ClosureResult(
      closedAt: now,
      cutoversBefore: cutoversBefore,
      cutoversAfter: cutoversAfter,
      productWarehousePairs: scopedPairs,
      legacyCostLayersRetained: legacyLayers,
    );
  }

  /// Must be called inside the startup writer transaction, before closure.
  /// Returns true unless all existing closure metadata, cutover markers and
  /// costing-history fields would make the closure a semantic no-op.
  Future<bool> needsRecoveryCheckpoint(String storeId) async {
    final closed = await _readMeta(closureMetaKey);
    final at = closed == null ? null : DateTime.tryParse(closed)?.toUtc();
    if (at == null || await _readMeta(closureStateMetaKey) != 'completed' ||
        await _readMeta(closureErrorMetaKey) != null ||
        await _readMeta(legacyLayerModeMetaKey) != 'read_only') return true;
    final atText = at.toIso8601String();
    final settings = await _db.customSelect(
        'SELECT value,updated_at FROM settings WHERE key=?',
        variables: [const Variable<String>(costingSettingKey)]).getSingleOrNull();
    if (settings?.data['value'] != 'batch') return true;
    final missing = await _db.customSelect(
      '''
      SELECT 1 FROM warehouse_inventory wi
      JOIN products p ON p.id=wi.product_id AND p.deleted_at='' AND p.track_stock=1
      WHERE wi.store_id=? AND trim(wi.warehouse_id)<>'' AND NOT EXISTS (
        SELECT 1 FROM unified_batch_cutovers uc WHERE uc.store_id=wi.store_id
          AND uc.warehouse_id=wi.warehouse_id AND uc.product_id=wi.product_id)
      LIMIT 1
      ''', variables: [Variable<String>(storeId.trim())]).getSingleOrNull();
    if (missing != null) return true;
    final canonicalId = 'unified_batch_phase4_${at.microsecondsSinceEpoch}';
    final canonical = await _db.customSelect(
      "SELECT * FROM costing_method_history WHERE id=? AND deleted_at=''",
      variables: [Variable<String>(canonicalId)]).getSingleOrNull();
    if (canonical == null) {
      // The original closure service also accepts precisely one already-open
      // batch interval when the base ID does not exist. In that case there is
      // no costing-history write. A base collision can select a fallback ID;
      // conservatively archive rather than assume its state.
      final collision = await _db.customSelect(
          'SELECT id FROM costing_method_history WHERE id=?',
          variables: [Variable<String>(canonicalId)]).getSingleOrNull();
      if (collision != null) return true;
      final open = await _db.customSelect(
          "SELECT method FROM costing_method_history WHERE deleted_at='' AND trim(effective_to)=''").get();
      return open.length != 1 ||
          !const {'batch','unified_batch'}.contains(
              open.single.data['method']?.toString().trim().toLowerCase());
    }
    final row = canonical.data;
    if (row['store_id'] != storeId.trim() ||
        !const {'batch','unified_batch'}.contains(row['method']?.toString().trim().toLowerCase()) ||
        row['effective_from'] != atText || row['effective_to'] != '' ||
        row['reason'] != 'Unified Batch Phase 4 production cutover' ||
        (row['branch_id']?.toString().trim() ?? '').isEmpty) return true;
    final repair = await _db.customSelect(
      '''
      SELECT 1 FROM costing_method_history WHERE deleted_at=''
        AND ((trim(effective_to)='' AND id<>?) OR
          (trim(effective_to)<>'' AND julianday(effective_to)<julianday(effective_from)))
      LIMIT 1
      ''', variables: [Variable<String>(canonicalId)]).getSingleOrNull();
    return repair != null;
  }

  Future<String> readClosureState() async {
    return (await _readMeta(closureStateMetaKey)) ?? 'pending';
  }

  Future<void> markBlocked({
    required Object error,
    DateTime? blockedAt,
  }) async {
    final at = (blockedAt ?? DateTime.now()).toUtc().toIso8601String();
    await _writeMeta(closureStateMetaKey, 'blocked', at);
    final text = error.toString().trim();
    await _writeMeta(
      closureErrorMetaKey,
      text.length <= 2000 ? text : text.substring(0, 2000),
      at,
    );
  }

  Future<double> _openingCost({
    required Product product,
    required String warehouseId,
    required String storeId,
    required ProductCost? productCost,
  }) async {
    final row = await _db.customSelect(
      r'''
      SELECT
        COALESCE((
          SELECT wi.quantity
          FROM warehouse_inventory wi
          WHERE wi.store_id = ? AND wi.warehouse_id = ? AND wi.product_id = ?
          LIMIT 1
        ), 0) AS warehouse_quantity,
        COUNT(sm.id) AS movement_count,
        COALESCE(SUM(sm.quantity), 0) AS movement_quantity,
        COALESCE(SUM(sm.quantity * sm.unit_cost), 0) AS carrying_value
      FROM stock_movements sm
      WHERE sm.store_id = ? AND sm.warehouse_id = ? AND sm.product_id = ?
        AND sm.deleted_at = ''
      ''',
      variables: <Variable<Object>>[
        Variable<String>(storeId),
        Variable<String>(warehouseId),
        Variable<String>(product.id),
        Variable<String>(storeId),
        Variable<String>(warehouseId),
        Variable<String>(product.id),
      ],
    ).getSingle();
    final warehouseQuantity =
        (row.data['warehouse_quantity'] as num? ?? 0).toDouble();
    final movementCount = (row.data['movement_count'] as num? ?? 0).toInt();
    final movementQuantity =
        (row.data['movement_quantity'] as num? ?? 0).toDouble();
    final carryingValue =
        (row.data['carrying_value'] as num? ?? 0).toDouble();
    if (warehouseQuantity > 0.000001 &&
        movementCount > 0 &&
        (movementQuantity - warehouseQuantity).abs() <= 0.000001 &&
        carryingValue >= -0.000001) {
      return max(0.0, carryingValue) / warehouseQuantity;
    }
    if ((productCost?.averageCost ?? 0) > 0) {
      return productCost!.averageCost;
    }
    if ((productCost?.lastCost ?? 0) > 0) return productCost!.lastCost;
    if (product.usdCost > 0) return product.usdCost;
    if (product.cost > 0) return product.cost;
    return 0;
  }

  Future<void> _assertUnifiedState(String storeId) async {
    final negative = await _db.customSelect(
      r'''
      SELECT bb.id, bb.product_id, bb.warehouse_id, bb.quantity
      FROM inventory_batch_balances bb
      WHERE bb.store_id = ? AND bb.quantity < -0.000001
      LIMIT 1
      ''',
      variables: <Variable<Object>>[Variable<String>(storeId)],
    ).getSingleOrNull();
    if (negative != null) {
      throw StateError(
        'Unified Batch Phase 4 found a negative batch balance for ${negative.data['product_id'] ?? ''}.',
      );
    }

    final virtualDeficitBalance = await _db.customSelect(
      r'''
      SELECT bb.batch_id, bb.product_id, bb.warehouse_id, bb.quantity
      FROM inventory_batch_balances bb
      INNER JOIN inventory_batches b ON b.id = bb.batch_id
        AND b.product_id = bb.product_id AND b.store_id = bb.store_id
      WHERE bb.store_id = ? AND bb.quantity > 0.000001
        AND (b.source_type = 'inventory_deficit' OR b.id LIKE 'deficit:%')
      LIMIT 1
      ''',
      variables: <Variable<Object>>[Variable<String>(storeId)],
    ).getSingleOrNull();
    if (virtualDeficitBalance != null) {
      throw StateError(
        'Unified Batch Phase 4 found a virtual negative-stock deficit carrying a physical batch balance for ${virtualDeficitBalance.data['product_id'] ?? ''}.',
      );
    }

    final drift = await _db.customSelect(
      r'''
      WITH scoped AS (
        SELECT store_id, warehouse_id, product_id FROM warehouse_inventory
        WHERE store_id = ?
        UNION
        SELECT store_id, warehouse_id, product_id FROM inventory_batch_balances
        WHERE store_id = ?
        UNION
        SELECT store_id, warehouse_id, product_id FROM inventory_stock_deficits
        WHERE store_id = ? AND status = 'open' AND quantity_open > 0.000001
      ), warehouse AS (
        SELECT store_id, warehouse_id, product_id, SUM(quantity) AS qty
        FROM warehouse_inventory
        WHERE store_id = ?
        GROUP BY store_id, warehouse_id, product_id
      ), batches AS (
        SELECT store_id, warehouse_id, product_id, SUM(quantity) AS qty
        FROM inventory_batch_balances
        WHERE store_id = ?
        GROUP BY store_id, warehouse_id, product_id
      ), deficits AS (
        SELECT store_id, warehouse_id, product_id, SUM(quantity_open) AS qty
        FROM inventory_stock_deficits
        WHERE store_id = ? AND status = 'open' AND quantity_open > 0.000001
        GROUP BY store_id, warehouse_id, product_id
      )
      SELECT s.product_id, s.warehouse_id,
             COALESCE(w.qty, 0) AS warehouse_qty,
             COALESCE(b.qty, 0) - COALESCE(d.qty, 0) AS batch_qty
      FROM scoped s
      LEFT JOIN warehouse w ON w.store_id = s.store_id
        AND w.warehouse_id = s.warehouse_id AND w.product_id = s.product_id
      LEFT JOIN batches b ON b.store_id = s.store_id
        AND b.warehouse_id = s.warehouse_id AND b.product_id = s.product_id
      LEFT JOIN deficits d ON d.store_id = s.store_id
        AND d.warehouse_id = s.warehouse_id AND d.product_id = s.product_id
      WHERE ABS(COALESCE(w.qty, 0)
        - (COALESCE(b.qty, 0) - COALESCE(d.qty, 0))) > 0.000001
      LIMIT 1
      ''',
      variables: <Variable<Object>>[
        Variable<String>(storeId),
        Variable<String>(storeId),
        Variable<String>(storeId),
        Variable<String>(storeId),
        Variable<String>(storeId),
        Variable<String>(storeId),
      ],
    ).getSingleOrNull();
    if (drift != null) {
      throw StateError(
        'Unified Batch Phase 4 reconciliation failed for product ${drift.data['product_id'] ?? ''} in warehouse ${drift.data['warehouse_id'] ?? ''}: warehouse=${drift.data['warehouse_qty'] ?? 0}, batches=${drift.data['batch_qty'] ?? 0}.',
      );
    }

    final invalidBatch = await _db.customSelect(
      r'''
      SELECT b.id, b.product_id, b.unit_cost, b.expiration_date,
             p.expiry_tracking_enabled, COALESCE(SUM(bb.quantity), 0) AS qty
      FROM inventory_batches b
      INNER JOIN products p ON p.id = b.product_id
      LEFT JOIN inventory_batch_balances bb ON bb.batch_id = b.id
        AND bb.store_id = b.store_id
      WHERE b.store_id = ? AND p.deleted_at = '' AND p.track_stock = 1
      GROUP BY b.id, b.product_id, b.unit_cost, b.expiration_date,
               p.expiry_tracking_enabled
      HAVING b.unit_cost < -0.000001
        OR (qty > 0.000001 AND p.expiry_tracking_enabled = 1
            AND trim(b.expiration_date) = '')
        OR (qty > 0.000001 AND p.expiry_tracking_enabled = 0
            AND trim(b.expiration_date) <> '')
      LIMIT 1
      ''',
      variables: <Variable<Object>>[Variable<String>(storeId)],
    ).getSingleOrNull();
    if (invalidBatch != null) {
      throw StateError(
        'Unified Batch Phase 4 found invalid batch metadata for ${invalidBatch.data['product_id'] ?? ''}.',
      );
    }

    final missingCutover = await _db.customSelect(
      r'''
      SELECT wi.product_id, wi.warehouse_id, wi.quantity
      FROM warehouse_inventory wi
      INNER JOIN products p ON p.id = wi.product_id
        AND p.deleted_at = '' AND p.track_stock = 1
      LEFT JOIN unified_batch_cutovers uc
        ON uc.store_id = wi.store_id AND uc.warehouse_id = wi.warehouse_id
        AND uc.product_id = wi.product_id
      WHERE wi.store_id = ? AND uc.id IS NULL
      LIMIT 1
      ''',
      variables: <Variable<Object>>[Variable<String>(storeId)],
    ).getSingleOrNull();
    if (missingCutover != null) {
      throw StateError(
        'Unified Batch Phase 4 is missing a cutover marker for product ${missingCutover.data['product_id'] ?? ''}.',
      );
    }

    final unbatchedOutbound = await _db.customSelect(
      r'''
      SELECT sm.id, sm.product_id, sm.warehouse_id, sm.movement_type
      FROM stock_movements sm
      INNER JOIN unified_batch_cutovers uc
        ON uc.store_id = sm.store_id AND uc.warehouse_id = sm.warehouse_id
        AND uc.product_id = sm.product_id
      INNER JOIN products p ON p.id = sm.product_id
        AND p.deleted_at = '' AND p.track_stock = 1
      WHERE sm.store_id = ? AND sm.deleted_at = ''
        AND sm.quantity < -0.000001 AND trim(sm.batch_id) = ''
        AND datetime(sm.movement_date) >= datetime(uc.cutover_at)
      LIMIT 1
      ''',
      variables: <Variable<Object>>[Variable<String>(storeId)],
    ).getSingleOrNull();
    if (unbatchedOutbound != null) {
      throw StateError(
        'Unified Batch Phase 4 found a post-cutover stock-out without batch identity: ${unbatchedOutbound.data['id'] ?? ''}.',
      );
    }
  }

  Future<void> _lockRuntimeCostingToBatch({
    required String storeId,
    required String branchId,
    required String deviceId,
    required DateTime at,
    required DateTime repairAt,
  }) async {
    final atText = at.toUtc().toIso8601String();
    final repairText = repairAt.toUtc().toIso8601String();
    await _db.customStatement(
      '''
      INSERT OR REPLACE INTO settings (key, value, updated_at)
      VALUES (?, 'batch', ?)
      ''',
      <Object?>[costingSettingKey, atText],
    );

    final canonicalBaseId =
        'unified_batch_phase4_${at.microsecondsSinceEpoch}';
    // The canonical id predates store-scoped identities. A reset/re-import can
    // therefore leave a deleted row with the same id from another store. Keep
    // that historical row intact and derive a stable store-scoped id for the
    // new active boundary instead of retrying the colliding INSERT forever.
    var canonicalId = canonicalBaseId;
    final baseCollision = await _db.customSelect(
      r'''
      SELECT store_id, deleted_at
      FROM costing_method_history
      WHERE id = ?
      LIMIT 1
      ''',
      variables: <Variable<Object>>[
        Variable<String>(canonicalBaseId),
      ],
    ).getSingleOrNull();
    if (baseCollision != null) {
      final collisionStoreId =
          baseCollision.data['store_id']?.toString().trim() ?? '';
      final collisionDeletedAt =
          baseCollision.data['deleted_at']?.toString().trim() ?? '';
      if (collisionDeletedAt.isNotEmpty ||
          (collisionStoreId.isNotEmpty && collisionStoreId != storeId)) {
        final safeStoreId = storeId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
        canonicalId = '$canonicalBaseId-$safeStoreId';
      }
    }
    final canonical = await _db.customSelect(
      r'''
      SELECT id, method, effective_from, effective_to, reason
      FROM costing_method_history
      WHERE id = ? AND deleted_at = ''
      LIMIT 1
      ''',
      variables: <Variable<Object>>[Variable<String>(canonicalId)],
    ).getSingleOrNull();

    if (canonical != null) {
      final canonicalMethod =
          canonical.data['method']?.toString().trim().toLowerCase() ?? '';
      if (!const <String>{'batch', 'unified_batch'}
          .contains(canonicalMethod)) {
        throw StateError(
          'Unified Batch Phase 4 history id collision: $canonicalId is not a batch costing row.',
        );
      }

      // A completed Phase 4 owns the only open costing interval forever.
      // Older builds could lazily seed additional "Initial costing method"
      // rows after the cutover. Keep those rows as evidence but make them
      // zero-duration instead of deleting them or moving the cutover boundary.
      await _db.customStatement(
        '''
        UPDATE costing_method_history
        SET effective_to = effective_from, updated_at = ?,
            sync_status = 'pending', last_modified_by_device_id = ?
        WHERE deleted_at = '' AND trim(effective_to) = '' AND id <> ?
        ''',
        <Object?>[repairText, deviceId, canonicalId],
      );

      // Also normalize any previously-created impossible interval (effective_to
      // before effective_from) left by an older manual/automatic repair.
      await _db.customStatement(
        '''
        UPDATE costing_method_history
        SET effective_to = effective_from, updated_at = ?,
            sync_status = 'pending', last_modified_by_device_id = ?
        WHERE deleted_at = '' AND trim(effective_to) <> ''
          AND julianday(effective_to) < julianday(effective_from)
        ''',
        <Object?>[repairText, deviceId],
      );

      // If an older repair accidentally closed or altered the canonical row,
      // restore the permanent Phase 4 boundary in place. Do not INSERT it again.
      await _db.customStatement(
        '''
        UPDATE costing_method_history
        SET method = 'batch', effective_from = ?, effective_to = '',
            reason = 'Unified Batch Phase 4 production cutover',
            updated_at = ?, sync_status = 'pending',
            last_modified_by_device_id = ?,
            store_id = CASE WHEN trim(store_id) = '' THEN ? ELSE store_id END,
            branch_id = CASE WHEN trim(branch_id) = '' THEN ? ELSE branch_id END
        WHERE id = ? AND deleted_at = ''
          AND (lower(trim(method)) NOT IN ('batch', 'unified_batch')
            OR trim(effective_from) <> ? OR trim(effective_to) <> ''
            OR reason <> 'Unified Batch Phase 4 production cutover'
            OR trim(store_id) = '' OR trim(branch_id) = '')
        ''',
        <Object?>[
          atText,
          repairText,
          deviceId,
          storeId,
          branchId,
          canonicalId,
          atText,
        ],
      );
      return;
    }

    final openRows = await _db.customSelect(
      r'''
      SELECT id, method
      FROM costing_method_history
      WHERE deleted_at = '' AND trim(effective_to) = ''
      ORDER BY effective_from DESC, id DESC
      ''',
    ).get();
    final alreadyLocked = openRows.length == 1 &&
        const <String>{'batch', 'unified_batch'}.contains(
          openRows.single.data['method']?.toString().trim().toLowerCase() ?? '',
        );
    if (alreadyLocked) return;

    await _db.customStatement(
      '''
      UPDATE costing_method_history
      SET effective_to = ?, updated_at = ?, sync_status = 'pending',
          last_modified_by_device_id = ?
      WHERE deleted_at = '' AND trim(effective_to) = ''
      ''',
      <Object?>[atText, repairText, deviceId],
    );
    await _db.customStatement(
      '''
      UPDATE costing_method_history
      SET effective_to = effective_from, updated_at = ?,
          sync_status = 'pending', last_modified_by_device_id = ?
      WHERE deleted_at = '' AND trim(effective_to) <> ''
        AND julianday(effective_to) < julianday(effective_from)
      ''',
      <Object?>[repairText, deviceId],
    );
    await _db.customStatement(
      '''
      INSERT INTO costing_method_history
        (id, entity_type, created_at, updated_at, deleted_at, device_id,
         sync_status, store_id, branch_id, version, last_modified_by_device_id,
         sort_index, method, effective_from, effective_to, reason)
      VALUES (?, 'costing_method_history', ?, ?, '', ?, 'pending', ?, ?, 1, ?,
              0, 'batch', ?, '', 'Unified Batch Phase 4 production cutover')
      ''',
      <Object?>[
        canonicalId,
        atText,
        repairText,
        deviceId,
        storeId,
        branchId,
        deviceId,
        atText,
      ],
    );
  }

  Future<int> _countCutovers(String storeId) async {
    final row = await _db.customSelect(
      'SELECT COUNT(*) AS count FROM unified_batch_cutovers WHERE store_id = ?',
      variables: <Variable<Object>>[Variable<String>(storeId)],
    ).getSingle();
    return (row.data['count'] as num? ?? 0).toInt();
  }

  Future<int> _countLegacyLayers(String storeId) async {
    final row = await _db.customSelect(
      r'''
      SELECT COUNT(*) AS count
      FROM inventory_cost_layers
      WHERE deleted_at = '' AND (store_id = ? OR trim(store_id) = '')
      ''',
      variables: <Variable<Object>>[Variable<String>(storeId)],
    ).getSingle();
    return (row.data['count'] as num? ?? 0).toInt();
  }

  Future<String?> _readMeta(String key) async {
    final row = await _db.customSelect(
      'SELECT value FROM migration_meta WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingleOrNull();
    final value = row?.data['value']?.toString().trim() ?? '';
    return value.isEmpty ? null : value;
  }

  Future<void> _writeMeta(String key, String value, String updatedAt) async {
    await _db.customStatement(
      '''
      INSERT OR REPLACE INTO migration_meta (key, value, updated_at)
      VALUES (?, ?, ?)
      ''',
      <Object?>[key, value, updatedAt],
    );
  }
}
