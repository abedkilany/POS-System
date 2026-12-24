import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/localized_domain_exception.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/inventory_count.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 't01c-m02-physical-inventory';

Future<({AppStore store, String warehouse})> _stockFixture() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: _productId,
    name: 'M02 physical inventory',
    code: 'M02-STOCK',
    stock: 0,
    cost: 4,
  ));
  final warehouse = await store.inventory.createWarehouse(name: 'M02 source');
  await store.inventory.adjustStock(
    productId: _productId,
    warehouseId: warehouse.id,
    quantityDelta: 8,
    reason: 'Eight base units with a unit cost of four',
  );
  return (store: store, warehouse: warehouse.id);
}

Future<InventoryCountSession> _shortage(AppStore store, String warehouse) async {
  final count = await store.inventory.createInventoryCountSession(
    warehouseId: warehouse,
  );
  await store.inventory.countInventoryLine(
    sessionId: count.id,
    productId: _productId,
    countedQty: 5,
  );
  return count;
}

Future<InventoryCountSession> _durableCount(
  VentioDriftDatabase db,
  String countId,
) async {
  final counts = await BusinessSqliteStore.readInventoryCounts(db);
  return counts.singleWhere((count) => count.id == countId);
}

Future<double> _quantity(AppStore store, String warehouse) =>
    support.sqliteWarehouseQuantity(
      productId: _productId,
      warehouseId: warehouse,
      storeId: store.runtime.identity.storeId,
    );

Future<List<QueryRow>> _operations(VentioDriftDatabase db, String operation) =>
    db.customSelect(
      'SELECT payload_json FROM sync_events WHERE entity_type = ? AND operation = ?',
      variables: [const Variable<String>('stock_movement'), Variable<String>(operation)],
    ).get();

Future<double> _batchQuantity(VentioDriftDatabase db, String warehouse) async {
  final row = await db.customSelect(
    '''
    SELECT COALESCE(SUM(b.quantity), 0) AS quantity
    FROM inventory_batch_balances b
    JOIN inventory_batches lot ON lot.id = b.batch_id
    WHERE lot.product_id = ? AND b.warehouse_id = ?
    ''',
    variables: [const Variable<String>(_productId), Variable<String>(warehouse)],
  ).getSingle();
  return (row.data['quantity'] as num).toDouble();
}

Future<List<QueryRow>> _journals(
  VentioDriftDatabase db,
  String referenceType,
) =>
    db.customSelect(
      '''
      SELECT entry.reference_id, line.account_id, line.debit, line.credit
      FROM journal_entries entry
      JOIN journal_lines line ON line.entry_id = entry.id
      WHERE entry.reference_type = ? AND entry.deleted_at = ''
      ''',
      variables: [Variable<String>(referenceType)],
    ).get();

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02 count approval posts the physical shortage and exact valuation', () async {
    final (:store, :warehouse) = await _stockFixture();
    final db = SqliteMigrationManager.database!;
    final count = await _shortage(store, warehouse);
    final before = await _durableCount(db, count.id);
    expect(before.isOpen, isTrue);
    expect(await _quantity(store, warehouse), 8);
    expect(await _batchQuantity(db, warehouse), 8);

    await store.inventory.approveInventoryCount(count.id);

    final approved = await _durableCount(db, count.id);
    final line = approved.lines.singleWhere((item) => item.productId == _productId);
    expect(approved.isApproved, isTrue);
    expect(approved.journalEntryId, isNotEmpty);
    expect(line.systemQtyAtApproval, 8);
    expect(line.countedQty, 5);
    expect(line.differenceQty, -3);
    expect(line.unitCost, 4);
    expect(line.differenceValue, 12);
    expect(await _quantity(store, warehouse), 5);
    expect(await _batchQuantity(db, warehouse), 5);

    final journal = await _journals(db, 'inventory_count');
    expect(
      journal.map((row) => (
        row.read<String>('reference_id'),
        row.read<String>('account_id'),
        row.read<double>('debit'),
        row.read<double>('credit'),
      )),
      unorderedEquals([
        (count.id, 'acc_inventory_count_loss', 12.0, 0.0),
        (count.id, 'acc_inventory_merchandise', 0.0, 12.0),
      ]),
    );
    final event = (await _operations(db, 'inventory_count')).single;
    final payload = jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>;
    expect(payload['referenceId'], count.id);
    expect(payload['productId'], _productId);
    expect(payload['warehouseId'], warehouse);
    expect(payload['quantity'], -3);

    await expectLater(
      store.inventory.approveInventoryCount(count.id),
      throwsA(isA<StateError>().having(
        (error) => error.message,
        'already approved',
        'Only open inventory count sessions can be approved.',
      )),
    );
    expect((await _durableCount(db, count.id)).journalEntryId, approved.journalEntryId);
    expect(await _quantity(store, warehouse), 5);
    expect(await _batchQuantity(db, warehouse), 5);
    expect(await _journals(db, 'inventory_count'), hasLength(2));
    expect(await _operations(db, 'inventory_count'), hasLength(1));
  });

  test('M02 approval journal abort restores count stock and movement', () async {
    final (:store, :warehouse) = await _stockFixture();
    final db = SqliteMigrationManager.database!;
    final count = await _shortage(store, warehouse);
    await db.customStatement('''
      CREATE TEMP TRIGGER m02_abort_count_journal
      BEFORE INSERT ON journal_entries
      WHEN NEW.reference_type = 'inventory_count'
      BEGIN
        SELECT RAISE(ABORT, 'm02 injected count journal write failure');
      END
    ''');
    try {
      await expectLater(
        store.inventory.approveInventoryCount(count.id),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('m02 injected count journal write failure'))),
      );
      final persisted = await _durableCount(db, count.id);
      expect(persisted.isOpen, isTrue);
      expect(persisted.journalEntryId, isEmpty);
      expect(persisted.lines.singleWhere((line) => line.productId == _productId).countedQty, 5);
      expect(await _quantity(store, warehouse), 8);
      expect(await _batchQuantity(db, warehouse), 8);
      expect(await _journals(db, 'inventory_count'), isEmpty);
      expect(await _operations(db, 'inventory_count'), isEmpty);
      expect(
        (await db.customSelect(
          "SELECT id FROM stock_movements WHERE movement_type = 'count_adjustment'",
        ).get()),
        isEmpty,
      );
    } finally {
      await db.customStatement('DROP TRIGGER m02_abort_count_journal');
    }

    await store.inventory.approveInventoryCount(count.id);
    expect((await _durableCount(db, count.id)).isApproved, isTrue);
    expect(await _quantity(store, warehouse), 5);
    expect(await _operations(db, 'inventory_count'), hasLength(1));
  });

  test('M02 count reversal restores the original lot and posts one linked compensation', () async {
    final (:store, :warehouse) = await _stockFixture();
    final db = SqliteMigrationManager.database!;
    final count = await _shortage(store, warehouse);
    await store.inventory.approveInventoryCount(count.id);
    final approved = await _durableCount(db, count.id);
    expect(await _quantity(store, warehouse), 5);
    final original = await db.customSelect(
      '''
      SELECT id, batch_id, quantity FROM stock_movements
      WHERE reference_id = ? AND movement_type = 'count_adjustment'
      ''',
      variables: [Variable<String>(count.id)],
    ).getSingle();
    expect(original.read<double>('quantity'), -3);
    expect(original.read<String>('batch_id'), isNotEmpty);

    await store.inventory.reverseInventoryCount(count.id, reason: 'Confirmed recount error');
    await store.inventory.reverseInventoryCount(count.id, reason: 'Confirmed recount error');

    final reversed = await _durableCount(db, count.id);
    expect(reversed.isReversed, isTrue);
    expect(reversed.reversalReason, 'Confirmed recount error');
    expect(reversed.journalEntryId, approved.journalEntryId);
    expect(reversed.reversalJournalEntryId, isNotEmpty);
    expect(await _quantity(store, warehouse), 8);
    expect(await _batchQuantity(db, warehouse), 8);
    final movements = await db.customSelect(
      '''
      SELECT id, batch_id, quantity, reversal_of_movement_id FROM stock_movements
      WHERE reference_id = ? AND movement_type IN ('count_adjustment', 'count_adjustment_reversal')
      AND deleted_at = ''
      ''',
      variables: [Variable<String>(count.id)],
    ).get();
    expect(movements, hasLength(2));
    final originalId = original.read<String>('id');
    expect(movements.singleWhere((row) => row.read<String>('id') == originalId)
        .read<double>('quantity'), -3);
    final compensating = movements.singleWhere((row) => row.read<String>('id') != originalId);
    expect(compensating.read<String>('reversal_of_movement_id'), originalId);
    expect(compensating.read<String>('batch_id'), original.read<String>('batch_id'));
    expect(compensating.read<double>('quantity'), 3);

    final journal = await db.customSelect(
      '''
      SELECT entry.id, entry.reversed_entry_id, line.account_id, line.debit, line.credit
      FROM journal_entries entry JOIN journal_lines line ON line.entry_id = entry.id
      WHERE entry.reversed_entry_id = ? AND entry.status = 'posted' AND entry.deleted_at = ''
      ''',
      variables: [Variable<String>(approved.journalEntryId)],
    ).get();
    expect(journal.map((row) => row.read<String>('id')).toSet().single, reversed.reversalJournalEntryId);
    expect(
      journal.map((row) => (
        row.read<String>('account_id'),
        row.read<double>('debit'),
        row.read<double>('credit'),
      )),
      unorderedEquals([
        ('acc_inventory_count_loss', 0.0, 12.0),
        ('acc_inventory_merchandise', 12.0, 0.0),
      ]),
    );
    final event = (await _operations(db, 'inventory_count_reversal')).single;
    final payload = jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>;
    expect(payload['referenceId'], count.id);
    expect(payload['reversalOfMovementId'], originalId);
    expect(payload['id'], compensating.read<String>('id'));
    expect(payload['quantity'], 3);
  });

  test('M02 a stock reader cannot approve a count or post a manual adjustment', () async {
    final (:store, :warehouse) = await _stockFixture();
    final db = SqliteMigrationManager.database!;
    final count = await _shortage(store, warehouse);
    const reader = AppUser(
      id: 'm02-stock-reader',
      fullName: 'Inventory reader',
      username: 'm02-stock-reader',
      passwordHash: '',
      roleId: 'm02-stock-reader',
      extraPermissions: {AppPermission.inventoryView},
    );
    await store.security.applySessionUser(
      activeUser: reader,
      currentRole: 'Inventory reader',
      permissions: const {AppPermission.inventoryView},
      rememberLogin: false,
    );

    expect(store.security.hasPermission(AppPermission.inventoryView), isTrue);
    expect(store.security.hasPermission(AppPermission.inventoryCountsManage), isFalse);
    expect(store.security.hasPermission(AppPermission.inventoryCorrectionsManage), isFalse);
    await expectLater(store.inventory.approveInventoryCount(count.id), throwsStateError);
    await expectLater(
      store.inventory.adjustStock(
        productId: _productId,
        warehouseId: warehouse,
        quantityDelta: 2,
        reason: 'Reader is not an adjustment operator',
        operationReferenceId: 'm02-reader-adjustment',
      ),
      throwsStateError,
    );

    expect((await _durableCount(db, count.id)).isOpen, isTrue);
    expect(await _quantity(store, warehouse), 8);
    expect(await _journals(db, 'inventory_count'), isEmpty);
    expect(await _operations(db, 'inventory_count'), isEmpty);
    expect(
      (await db.customSelect(
        'SELECT id FROM stock_movements WHERE movement_group_id = ?',
        variables: [const Variable<String>('m02-reader-adjustment')],
      ).get()),
      isEmpty,
    );
  });

  test('M02 waste movement failure unwinds prior batch and ledger writes', () async {
    final (:store, :warehouse) = await _stockFixture();
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TEMP TRIGGER m02_abort_waste_movement
      BEFORE INSERT ON stock_movements
      WHEN NEW.movement_type = 'waste'
      BEGIN
        SELECT RAISE(ABORT, 'm02 injected waste movement failure');
      END
    ''');
    Future<void> record() => store.inventory.recordWasteLoss(
      productId: _productId,
      warehouseId: warehouse,
      quantity: 3,
      reason: 'Expired stock fixture',
      adjustmentCategory: 'expired',
    );
    try {
      await expectLater(
        record(),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('m02 injected waste movement failure'))),
      );
      expect(await _quantity(store, warehouse), 8);
      expect(await _batchQuantity(db, warehouse), 8);
      expect(await _journals(db, 'inventory_waste'), isEmpty);
      expect(await _operations(db, 'inventory_waste'), isEmpty);
      expect(
        (await db.customSelect(
          "SELECT id FROM stock_movements WHERE movement_type = 'waste'",
        ).get()),
        isEmpty,
      );
    } finally {
      await db.customStatement('DROP TRIGGER m02_abort_waste_movement');
    }

    await record();
    expect(await _quantity(store, warehouse), 5);
    expect(await _batchQuantity(db, warehouse), 5);
    expect(await _journals(db, 'inventory_waste'), hasLength(2));
    expect(await _operations(db, 'inventory_waste'), hasLength(1));
  });

  test('M02 waste posting rejects an unauthorized actor and zero authorized quantity', () async {
    final (:store, :warehouse) = await _stockFixture();
    final db = SqliteMigrationManager.database!;
    const reader = AppUser(
      id: 'm02-waste-reader',
      fullName: 'Waste reader',
      username: 'm02-waste-reader',
      passwordHash: '',
      roleId: 'm02-waste-reader',
      extraPermissions: {AppPermission.inventoryView},
    );
    await store.security.applySessionUser(
      activeUser: reader,
      currentRole: 'Waste reader',
      permissions: const {},
      rememberLogin: false,
    );
    expect(store.security.hasPermission(AppPermission.inventoryView), isTrue);
    expect(store.security.hasPermission(AppPermission.inventoryWasteManage), isFalse);
    Future<void> record(double quantity) => store.inventory.recordWasteLoss(
      productId: _productId, warehouseId: warehouse, quantity: quantity,
      reason: 'Waste boundary fixture',
    );
    await expectLater(record(3), throwsStateError);
    await store.security.applySessionUser(
      activeUser: reader.copyWith(extraPermissions: const {AppPermission.inventoryWasteManage}),
      currentRole: 'Waste operator',
      permissions: const {},
      rememberLogin: false,
    );
    expect(store.security.hasPermission(AppPermission.inventoryWasteManage), isTrue);
    await expectLater(record(0), throwsArgumentError);
    expect(await _quantity(store, warehouse), 8);
    expect(await _batchQuantity(db, warehouse), 8);
    expect(await _journals(db, 'inventory_waste'), isEmpty);
    expect(await _operations(db, 'inventory_waste'), isEmpty);
  });

  test('M02 one-line order rejects a zero quantity and identical warehouses', () async {
    final (:store, :warehouse) = await _stockFixture();
    final db = SqliteMigrationManager.database!;
    final target = await store.inventory.createWarehouse(name: 'M02 invalid order destination');
    expect(store.security.hasPermission(AppPermission.inventoryWarehousesManage), isTrue);

    Future<WarehouseTransferOrder> order(String destination, double quantity) =>
        store.inventory.createWarehouseTransferOrder(
          fromWarehouseId: warehouse,
          toWarehouseId: destination,
          items: [WarehouseTransferOrderItem(
            productId: _productId, productName: 'M02 physical inventory', quantity: quantity,
          )],
        );
    await expectLater(order(target.id, 0), throwsArgumentError);
    await expectLater(order(warehouse, 2), throwsArgumentError);
    expect(await _quantity(store, warehouse), 8);
    expect(await _quantity(store, target.id), 0);
    expect(await BusinessSqliteStore.readWarehouseTransferOrders(db), isEmpty);
    expect(await _operations(db, 'warehouse_transfer_order'), isEmpty);
  });

  // Static T01c witnesses only; all execution evidence remains NOT_RUN.
  test(
    'AUD-T01C-M02-W1-INV-015-INVALID_BOUNDARY: empty and expiry counts stay open',
    () async {
      final (:store, :warehouse) = await _stockFixture();
      final db = SqliteMigrationManager.database!;
      final expiryProduct = support
          .phase5Product(
            id: 't01c-m02-expiry-count-product',
            code: 'M02-EXP-COUNT',
            name: 'M02 expiry count product',
            stock: 0,
            cost: 4,
          )
          .copyWith(expiryTrackingEnabled: true, expiryEntryRequired: true);
      await store.catalog.addOrUpdateProduct(expiryProduct);
      final count = await store.inventory.createInventoryCountSession(
        warehouseId: warehouse,
      );
      await expectLater(
        store.inventory.approveInventoryCount(count.id),
        throwsA(isA<StateError>().having(
          (error) => error.message,
          'empty-count rejection',
          'No counted products to approve.',
        )),
      );
      expect((await _durableCount(db, count.id)).isOpen, isTrue);
      expect(await _quantity(store, warehouse), 8);
      expect(await _batchQuantity(db, warehouse), 8);
      expect(await _journals(db, 'inventory_count'), isEmpty);
      expect(await _operations(db, 'inventory_count'), isEmpty);

      final syncRowsBeforeExpiryRejection = await db.customSelect(
        '''
        SELECT id FROM sync_events
        WHERE entity_type = 'inventory_count' AND entity_id = ?
        ''',
        variables: [Variable<String>(count.id)],
      ).get();
      await store.inventory.countInventoryLine(
        sessionId: count.id,
        productId: expiryProduct.id,
        countedQty: 1,
      );
      await expectLater(
        store.inventory.approveInventoryCount(count.id),
        throwsA(isA<LocalizedDomainException>().having(
          (error) => error.key,
          'expiry count rejection',
          'error_count_expiry_product_by_batch',
        )),
      );

      final persisted = await _durableCount(db, count.id);
      expect(persisted.isOpen, isTrue);
      expect(
        persisted
            .lines
            .singleWhere((line) => line.productId == expiryProduct.id)
            .countedQty,
        1,
      );
      expect(await _quantity(store, warehouse), 8);
      expect(await _batchQuantity(db, warehouse), 8);
      expect(await _journals(db, 'inventory_count'), isEmpty);
      expect(await _operations(db, 'inventory_count'), isEmpty);
      expect(
        await db.customSelect(
          '''
          SELECT id FROM sync_events
          WHERE entity_type = 'inventory_count' AND entity_id = ?
          ''',
          variables: [Variable<String>(count.id)],
        ).get(),
        hasLength(syncRowsBeforeExpiryRejection.length),
      );
    },
  );

  test(
    'AUD-T01C-M02-W1-INV-015-SYNC: approval publishes the approved count payload',
    () async {
      final (:store, :warehouse) = await _stockFixture();
      final db = SqliteMigrationManager.database!;
      final count = await _shortage(store, warehouse);

      await store.inventory.approveInventoryCount(count.id);

      final rows = await db.customSelect(
        '''
        SELECT payload_json FROM sync_events
        WHERE entity_type = 'inventory_count' AND entity_id = ?
        ORDER BY sequence DESC, created_at DESC
        ''',
        variables: [Variable<String>(count.id)],
      ).get();
      final approvedPayloads = rows
          .map((row) => jsonDecode(row.read<String>('payload_json')))
          .whereType<Map<String, dynamic>>()
          .where((payload) => payload['status'] == 'approved')
          .toList();

      expect(approvedPayloads, hasLength(1));
      final payload = approvedPayloads.single;
      expect(payload['id'], count.id);
      expect(payload['warehouseId'], warehouse);
      final lines = payload['lines'] as List<dynamic>;
      expect(lines, hasLength(1));
      expect(lines.single, containsPair('productId', _productId));
      expect(lines.single, containsPair('countedQty', 5));
      expect(lines.single, containsPair('differenceQty', -3));
      expect(lines.single, containsPair('differenceValue', 12));
    },
  );

  test('M02 transfer order converts two packs and persists both stock legs', () async {
    final (:store, :warehouse) = await _stockFixture();
    final db = SqliteMigrationManager.database!;
    final target = await store.inventory.createWarehouse(name: 'M02 destination');
    await store.sync.ensureLoaded();
    final order = await store.inventory.createWarehouseTransferOrder(
      fromWarehouseId: warehouse,
      toWarehouseId: target.id,
      items: const [
        WarehouseTransferOrderItem(
          productId: _productId,
          productName: 'M02 physical inventory',
          quantity: 2,
          unitId: 'fixture-pack',
          unitName: 'Pack of three',
          conversionToBase: 3,
        ),
      ],
    );

    final persisted = (await BusinessSqliteStore.readWarehouseTransferOrders(db))
        .singleWhere((saved) => saved.id == order.id);
    expect(persisted.status, 'completed');
    expect(persisted.fromWarehouseId, warehouse);
    expect(persisted.toWarehouseId, target.id);
    expect(persisted.items.single.quantity, 2);
    expect(persisted.items.single.baseQuantity, 6);
    expect(persisted.items.single.unitCost, 4);
    expect(persisted.totalUnits, 6);
    expect(await _batchQuantity(db, warehouse), 2);
    expect(await _batchQuantity(db, target.id), 6);
    expect(await _quantity(store, warehouse), 2);
    expect(await _quantity(store, target.id), 6);
    final legs = await db.customSelect(
      '''
      SELECT warehouse_id, movement_type, quantity
      FROM stock_movements WHERE movement_group_id = ? AND deleted_at = ''
      ''',
      variables: [Variable<String>(order.id)],
    ).get();
    expect(
      legs.map((leg) => (
        leg.read<String>('warehouse_id'),
        leg.read<String>('movement_type'),
        leg.read<double>('quantity'),
      )),
      unorderedEquals([(warehouse, 'transfer_out', -6.0), (target.id, 'transfer_in', 6.0)]),
    );
    final physicalEvents = await _operations(db, 'warehouse_transfer_order');
    expect(
      physicalEvents.map((row) {
        final payload = jsonDecode(row.read<String>('payload_json')) as Map<String, dynamic>;
        return (payload['referenceId'], payload['warehouseId'], payload['quantity']);
      }),
      unorderedEquals([(order.id, warehouse, -6.0), (order.id, target.id, 6.0)]),
    );
    final document = store.sync.changes.singleWhere(
      (event) => event.entityType == 'warehouse_transfer_order'
          && event.entityId == order.id
          && event.operation == 'create',
    ).payload;
    expect(document['fromWarehouseId'], warehouse);
    expect(document['toWarehouseId'], target.id);
    final item = (document['items'] as List<dynamic>).single as Map<String, dynamic>;
    expect(item['productId'], _productId);
    expect(item['baseQuantity'], 6);
    expect(item['unitCost'], 4);
  });
  test('M02 single transfer preserves accounting value and publishes exact legs', () async {
    final (:store, :warehouse) = await _stockFixture();
    final db = SqliteMigrationManager.database!;
    final target = await store.inventory.createWarehouse(name: 'M02 single destination');
    final beforeJournal = await db.customSelect(
      'SELECT id FROM journal_entries ORDER BY id',
    ).get();
    await store.sync.ensureLoaded();

    await store.inventory.transferStock(
      productId: _productId,
      fromWarehouseId: warehouse,
      toWarehouseId: target.id,
      quantity: 3,
    );

    expect(await _quantity(store, warehouse), 5);
    expect(await _quantity(store, target.id), 3);
    expect(await _batchQuantity(db, warehouse), 5);
    expect(await _batchQuantity(db, target.id), 3);
    final movements = await db.customSelect(
      '''
      SELECT warehouse_id, movement_type, quantity, unit_cost, movement_group_id, batch_id
      FROM stock_movements
      WHERE product_id = ? AND movement_type IN ('transfer_out', 'transfer_in')
      ''',
      variables: [const Variable<String>(_productId)],
    ).get();
    expect(
      movements.map((row) => (
        row.read<String>('warehouse_id'),
        row.read<String>('movement_type'),
        row.read<double>('quantity'),
        row.read<double>('unit_cost'),
      )),
      unorderedEquals([
        (warehouse, 'transfer_out', -3.0, 4.0),
        (target.id, 'transfer_in', 3.0, 4.0),
      ]),
    );
    final transferId = movements.map((row) => row.read<String>('movement_group_id')).toSet().single;
    expect(transferId, isNotEmpty);
    expect(movements.map((row) => row.read<String>('batch_id')).toSet().single, isNotEmpty);
    final events = await _operations(db, 'warehouse_transfer');
    expect(
      events.map((event) {
        final leg = jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>;
        return (leg['referenceId'], leg['warehouseId'], leg['quantity']);
      }),
      unorderedEquals([(transferId, warehouse, -3.0), (transferId, target.id, 3.0)]),
    );
    final document = store.sync.changes.singleWhere(
      (event) => event.entityType == 'warehouse_transfer' && event.entityId == transferId,
    ).payload;
    expect(document['fromWarehouseId'], warehouse);
    expect(document['toWarehouseId'], target.id);
    expect(document['productId'], _productId);
    expect(document['quantity'], 3);
    final legs = document['movements'] as List<dynamic>;
    expect(
      legs.map((item) => (item['warehouseId'], item['quantity'])),
      unorderedEquals([(warehouse, -3.0), (target.id, 3.0)]),
    );
    expect(
      (await db.customSelect('SELECT id FROM journal_entries ORDER BY id').get())
          .map((row) => row.read<String>('id')),
      orderedEquals(beforeJournal.map((row) => row.read<String>('id'))),
    );
  });

  test('M02 destination movement abort unwinds both single transfer stock legs', () async {
    final (:store, :warehouse) = await _stockFixture();
    final db = SqliteMigrationManager.database!;
    final target = await store.inventory.createWarehouse(name: 'M02 abort destination');
    await db.customStatement('''
      CREATE TEMP TRIGGER m02_abort_transfer_in
      BEFORE INSERT ON stock_movements
      WHEN NEW.movement_type = 'transfer_in'
      BEGIN
        SELECT RAISE(ABORT, 'm02 injected destination movement failure');
      END
    ''');
    Future<void> transfer() => store.inventory.transferStock(
      productId: _productId,
      fromWarehouseId: warehouse,
      toWarehouseId: target.id,
      quantity: 3,
    );
    try {
      await expectLater(
        transfer(),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('m02 injected destination movement failure'))),
      );
      expect(await _quantity(store, warehouse), 8);
      expect(await _quantity(store, target.id), 0);
      expect(await _batchQuantity(db, warehouse), 8);
      expect(await _batchQuantity(db, target.id), 0);
      expect(await _operations(db, 'warehouse_transfer'), isEmpty);
      expect(
        await db.customSelect(
          '''
          SELECT id FROM stock_movements
          WHERE product_id = ? AND movement_type IN ('transfer_out', 'transfer_in')
          ''',
          variables: [const Variable<String>(_productId)],
        ).get(),
        isEmpty,
      );
      expect(
        await db.customSelect(
          "SELECT id FROM sync_events WHERE entity_type = 'warehouse_transfer'",
        ).get(),
        isEmpty,
      );
    } finally {
      await db.customStatement('DROP TRIGGER m02_abort_transfer_in');
    }

    await transfer();
    expect(await _quantity(store, warehouse), 5);
    expect(await _quantity(store, target.id), 3);
  });
}
