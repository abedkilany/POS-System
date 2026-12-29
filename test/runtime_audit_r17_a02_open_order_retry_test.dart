import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

Future<Map<String, int>> _durableOutboxCounts(String orderId) async {
  final db = SqliteMigrationManager.database!;
  final events = await db.customSelect(
    'SELECT COUNT(*) AS n FROM sync_events '
    "WHERE entity_type = 'manufacturing_order' AND entity_id = ? "
    "AND operation = 'update'",
    variables: <Variable<Object>>[Variable<String>(orderId)],
  ).getSingle();
  final pending = await db.customSelect(
    'SELECT COUNT(*) AS n FROM pending_sync_changes '
    "WHERE entity_type = 'manufacturing_order' AND entity_id = ? "
    "AND operation = 'update'",
    variables: <Variable<Object>>[Variable<String>(orderId)],
  ).getSingle();
  final queue = await db.customSelect(
    'SELECT COUNT(*) AS n FROM sync_queue q '
    'JOIN sync_events e ON e.id = q.change_id '
    "WHERE e.entity_type = 'manufacturing_order' AND e.entity_id = ? "
    "AND e.operation = 'update'",
    variables: <Variable<Object>>[Variable<String>(orderId)],
  ).getSingle();
  return <String, int>{
    'events': (events.data['n'] as num).toInt(),
    'pending': (pending.data['n'] as num).toInt(),
    'queue': (queue.data['n'] as num).toInt(),
  };
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'same open-order edit request replays once; a distinct edit adds one event',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-order-editor',
          fullName: 'R17 Order Editor',
          username: 'r17-order-editor',
          passwordHash: '',
          roleId: 'r17-order-editor-role',
          extraPermissions: <String>{
            AppPermission.inventoryManufacturingManage,
            AppPermission.productsCreate,
          },
        ),
        currentRole: 'r17-order-editor-role',
        permissions: const <String>{
          AppPermission.inventoryManufacturingManage,
          AppPermission.productsCreate,
        },
        rememberLogin: false,
      );
      final raw = support.phase5Product(
        id: 'r17-order-raw',
        code: 'R17-ORDER-RAW',
        name: 'R17 raw material',
        stock: 0,
        cost: 4,
      );
      final output = support.phase5Product(
        id: 'r17-order-output',
        code: 'R17-ORDER-OUTPUT',
        name: 'R17 finished good',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(raw);
      await store.catalog.addOrUpdateProduct(output);
      final bom = await store.inventory.createBillOfMaterials(
        name: 'R17 order BOM',
        outputProductId: output.id,
        outputQuantity: 1,
        components: <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: raw.id,
            productName: raw.name,
            quantity: 1,
          ),
        ],
        requestId: 'r17-order-bom-create',
      );
      final order = await store.inventory.startManufacturingOrder(
        bomId: bom.id,
        quantity: 2,
        requestId: 'r17-order-create',
      );

      Future<ManufacturingOrder> update({
        required String requestId,
        required double quantity,
        required String notes,
      }) =>
          store.inventory.updateManufacturingOrder(
            id: order.id,
            bomId: bom.id,
            quantity: quantity,
            rawMaterialsWarehouseId: '',
            rawMaterialsWarehouseName: '',
            finishedGoodsWarehouseId: '',
            finishedGoodsWarehouseName: '',
            notes: notes,
            requestId: requestId,
          );

      final first = await update(
        requestId: 'r17-order-edit-1',
        quantity: 5,
        notes: 'same edit intent',
      );
      final firstReadback = await _durableOutboxCounts(order.id);
      expect(firstReadback['events'], 1);
      final replay = await update(
        requestId: 'r17-order-edit-1',
        quantity: 5,
        notes: 'same edit intent',
      );
      expect(replay.id, first.id);
      expect(replay.version, first.version);
      expect(await _durableOutboxCounts(order.id), firstReadback);

      final distinct = await update(
        requestId: 'r17-order-edit-2',
        quantity: 7,
        notes: 'distinct edit intent',
      );
      final secondReadback = await _durableOutboxCounts(order.id);
      expect(distinct.version, first.version + 1);
      expect(secondReadback['events'], firstReadback['events']! + 1);
      final durableOrder = await SqliteMigrationManager.database!.customSelect(
        'SELECT quantity, notes, version FROM manufacturing_orders WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(order.id)],
      ).getSingle();
      expect(durableOrder.data['quantity'], 7);
      expect(durableOrder.data['notes'], 'distinct edit intent');
      expect(durableOrder.data['version'], first.version + 1);

      final pageSource =
          _source('lib/features/inventory/manufacturing_page_methods_03.dart');
      final writerSource =
          _source('lib/data/app_store_manufacturing_order_lifecycle.dart');
      expect(
        pageSource,
        contains('await _submitManufacturingIntent((requestId) async {'),
      );
      expect(pageSource, contains('requestId: requestId,'));
      expect(
        writerSource,
        contains("_createIntentKey('manufacturing_order_update', requestId)"),
      );
      expect(writerSource, contains('_persistBusinessAndSync('));
      expect(
        writerSource,
        contains('_saveCreateIntent(sqliteDb, intentKey, fingerprint)'),
      );
    },
  );
}
