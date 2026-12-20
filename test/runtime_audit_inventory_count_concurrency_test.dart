import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/inventory_count.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<({String productId, String warehouseId, InventoryCountSession session})>
    _createCountFixture({
  required AppStore store,
  required String suffix,
  required double systemQuantity,
  required double countedQuantity,
}) async {
  final productId = 'audit-count-r12-$suffix';
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: productId,
    code: 'R12-$suffix',
    name: 'R12 inventory count $suffix',
    stock: 0,
    cost: 6,
  ));
  final warehouse = await store.inventory.createWarehouse(
    name: 'R12 warehouse $suffix',
    code: 'R12-$suffix',
  );
  if (systemQuantity > 0) {
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: systemQuantity,
      reason: 'R12 isolated count fixture',
    );
  }
  final session = await store.inventory.createInventoryCountSession(
    notes: 'R12 isolated inventory count fixture',
    warehouseId: warehouse.id,
    warehouseName: warehouse.name,
  );
  await store.inventory.countInventoryLine(
    sessionId: session.id,
    productId: productId,
    countedQty: countedQuantity,
  );
  final countedSession = store.inventory.inventoryCountSessions.singleWhere(
    (item) => item.id == session.id,
  );
  return (
    productId: productId,
    warehouseId: warehouse.id,
    session: countedSession,
  );
}

Future<bool> _succeeds(Future<void> operation) async {
  try {
    await operation;
    return true;
  } catch (_) {
    return false;
  }
}

Future<int> _countRows(
  VentioDriftDatabase database,
  String sql,
  String value,
) async {
  final row = await database.customSelect(
    sql,
    variables: <Variable<Object>>[Variable<String>(value)],
  ).getSingle();
  return (row.data['c'] as num?)?.toInt() ?? 0;
}

Future<int> _countAdjustments(
  VentioDriftDatabase database,
  String sessionId,
) =>
    _countRows(
      database,
      '''
      SELECT COUNT(*) AS c
      FROM stock_movements
      WHERE reference_id = ? AND movement_type = 'count_adjustment'
        AND deleted_at = ''
      ''',
      sessionId,
    );

Future<int> _countPostedJournals(
  VentioDriftDatabase database,
  String sessionId,
) =>
    _countRows(
      database,
      '''
      SELECT COUNT(*) AS c
      FROM journal_entries
      WHERE reference_type = 'inventory_count' AND reference_id = ?
        AND deleted_at = '' AND status = 'posted'
      ''',
      sessionId,
    );

Future<int> _countApprovalAudits(
  VentioDriftDatabase database,
  String sessionId,
) =>
    _countRows(
      database,
      '''
      SELECT COUNT(*) AS c
      FROM accounting_audit_log
      WHERE action = 'approve_inventory_count'
        AND entity_type = 'inventory_count' AND reference_id = ?
      ''',
      sessionId,
    );

void main() {
  group('R12 inventory-count approval guards', () {
    tearDown(support.shutdownPhase5SqliteStoreForTesting);

    test(
      'concurrent zero-variance approvals produce one terminal approval audit',
      () async {
        final store = await support.readyPhase5SqliteStore();
        final database = SqliteMigrationManager.database!;
        final fixture = await _createCountFixture(
          store: store,
          suffix: 'zero-race',
          systemQuantity: 3,
          countedQuantity: 3,
        );

        final results = await Future.wait<bool>(<Future<bool>>[
          _succeeds(store.inventory.approveInventoryCount(fixture.session.id)),
          _succeeds(store.inventory.approveInventoryCount(fixture.session.id)),
        ]);

        expect(results.where((succeeded) => succeeded), hasLength(1));
        final saved = store.inventory.inventoryCountSessions.singleWhere(
          (item) => item.id == fixture.session.id,
        );
        expect(saved.isApproved, isTrue);
        final persisted = (await BusinessSqliteStore.readInventoryCounts(database))
            .singleWhere((item) => item.id == fixture.session.id);
        expect(persisted.isApproved, isTrue);
        expect(await _countAdjustments(database, fixture.session.id), 0);
        expect(await _countPostedJournals(database, fixture.session.id), 0);
        expect(await _countApprovalAudits(database, fixture.session.id), 1);
      },
    );

    test(
      'an accepted edit racing with approval is present in the approved quantity',
      () async {
        final store = await support.readyPhase5SqliteStore();
        final database = SqliteMigrationManager.database!;
        final fixture = await _createCountFixture(
          store: store,
          suffix: 'edit-race',
          systemQuantity: 5,
          countedQuantity: 4,
        );

        final approval = _succeeds(
          store.inventory.approveInventoryCount(fixture.session.id),
        );
        final edit = _succeeds(
          store.inventory.countInventoryLine(
            sessionId: fixture.session.id,
            productId: fixture.productId,
            countedQty: 3,
            note: 'R12 concurrent edit',
          ),
        );
        final results = await Future.wait<bool>(<Future<bool>>[approval, edit]);

        expect(results.first, isTrue);
        final approved = store.inventory.inventoryCountSessions.singleWhere(
          (item) => item.id == fixture.session.id,
        );
        expect(approved.isApproved, isTrue);
        final approvedLine = approved.lines.singleWhere(
          (line) => line.productId == fixture.productId,
        );
        final expectedCountedQuantity = results[1] ? 3.0 : 4.0;
        expect(approvedLine.countedQty, expectedCountedQuantity);
        expect(approvedLine.differenceQty, expectedCountedQuantity - 5);
        final persisted = (await BusinessSqliteStore.readInventoryCounts(database))
            .singleWhere((item) => item.id == fixture.session.id);
        final persistedLine = persisted.lines.singleWhere(
          (line) => line.productId == fixture.productId,
        );
        expect(persisted.isApproved, isTrue);
        expect(persistedLine.countedQty, expectedCountedQuantity);
        expect(persistedLine.differenceQty, expectedCountedQuantity - 5);
        expect(
          await support.sqliteWarehouseQuantity(
            productId: fixture.productId,
            warehouseId: fixture.warehouseId,
            storeId: store.runtime.identity.storeId,
          ),
          expectedCountedQuantity,
        );
        expect(await _countAdjustments(database, fixture.session.id), 1);
        expect(await _countPostedJournals(database, fixture.session.id), 1);
        expect(await _countApprovalAudits(database, fixture.session.id), 1);
      },
    );

    test(
      'cancellation racing ahead of approval prevents stale approval effects',
      () async {
        final store = await support.readyPhase5SqliteStore();
        final database = SqliteMigrationManager.database!;
        final fixture = await _createCountFixture(
          store: store,
          suffix: 'cancel-race',
          systemQuantity: 5,
          countedQuantity: 4,
        );

        final cancellation = _succeeds(
          store.inventory.cancelInventoryCount(fixture.session.id),
        );
        final approval = _succeeds(
          store.inventory.approveInventoryCount(fixture.session.id),
        );
        final results =
            await Future.wait<bool>(<Future<bool>>[cancellation, approval]);

        expect(results.first, isTrue);
        expect(results.last, isFalse);
        final saved = store.inventory.inventoryCountSessions.singleWhere(
          (item) => item.id == fixture.session.id,
        );
        expect(saved.status, 'cancelled');
        final persisted = (await BusinessSqliteStore.readInventoryCounts(database))
            .singleWhere((item) => item.id == fixture.session.id);
        expect(persisted.status, 'cancelled');
        expect(await _countAdjustments(database, fixture.session.id), 0);
        expect(await _countPostedJournals(database, fixture.session.id), 0);
        expect(await _countApprovalAudits(database, fixture.session.id), 0);
      },
    );

    test(
      'a late-arriving movement with an earlier business date blocks approval',
      () async {
        final store = await support.readyPhase5SqliteStore();
        final database = SqliteMigrationManager.database!;
        final fixture = await _createCountFixture(
          store: store,
          suffix: 'backdated',
          systemQuantity: 3,
          countedQuantity: 3,
        );
        final countedAt = fixture.session.lines
            .singleWhere((line) => line.productId == fixture.productId)
            .countedAt!;
        final lateCreatedAt = countedAt.add(const Duration(seconds: 2));
        final earlierMovementDate =
            countedAt.subtract(const Duration(seconds: 2));

        // This direct insert models a movement received after counting whose
        // business date was backdated. It is fixture setup for the stale-count
        // guard and does not modify the product or batch balance.
        await database.customStatement(
          '''
          INSERT INTO stock_movements
            (id, entity_type, created_at, updated_at, store_id, branch_id,
             product_id, product_name, movement_type, quantity, movement_date,
             reference_id, reference_no, reason, adjustment_category,
             warehouse_id, warehouse_name, movement_group_id, document_line_id,
             idempotency_key, unit_cost, batch_id)
          VALUES (?, 'stockMovement', ?, ?, ?, ?, ?, ?, 'inventory_adjustment',
                  1, ?, ?, ?, 'Late-arriving backdated fixture', 'other',
                  ?, ?, ?, ?, ?, 6, '')
          ''',
          <Object?>[
            'r12-backdated-' + fixture.productId,
            lateCreatedAt.toUtc().toIso8601String(),
            lateCreatedAt.toUtc().toIso8601String(),
            store.runtime.identity.storeId,
            store.runtime.identity.branchId,
            fixture.productId,
            'R12 late backdated fixture',
            earlierMovementDate.toUtc().toIso8601String(),
            'r12-backdated-reference-' + fixture.productId,
            'R12-BACKDATED',
            fixture.warehouseId,
            'R12 backdated warehouse',
            'r12-backdated-group-' + fixture.productId,
            'r12-backdated-line-' + fixture.productId,
            'r12-backdated-key-' + fixture.productId,
          ],
        );

        await expectLater(
          store.inventory.approveInventoryCount(fixture.session.id),
          throwsA(isA<StateError>()),
        );

        final saved = store.inventory.inventoryCountSessions.singleWhere(
          (item) => item.id == fixture.session.id,
        );
        expect(saved.isOpen, isTrue);
        final persisted = (await BusinessSqliteStore.readInventoryCounts(database))
            .singleWhere((item) => item.id == fixture.session.id);
        expect(persisted.isOpen, isTrue);
        expect(await _countAdjustments(database, fixture.session.id), 0);
        expect(await _countPostedJournals(database, fixture.session.id), 0);
      },
    );
  });
}
