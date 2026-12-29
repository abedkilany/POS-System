import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

Future<int> _eventCount(String bomId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM sync_events '
    "WHERE entity_type = 'bill_of_materials' AND entity_id = ? "
    "AND operation = 'update'",
    variables: <Variable<Object>>[Variable<String>(bomId)],
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'same BOM update request replays once and a distinct edit records once',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-bom-editor',
          fullName: 'R17 BOM Editor',
          username: 'r17-bom-editor',
          passwordHash: '',
          roleId: 'r17-bom-editor-role',
          extraPermissions: <String>{
            AppPermission.inventoryManufacturingManage,
            AppPermission.productsCreate,
          },
        ),
        currentRole: 'r17-bom-editor-role',
        permissions: const <String>{
          AppPermission.inventoryManufacturingManage,
          AppPermission.productsCreate,
        },
        rememberLogin: false,
      );
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'r17-bom-raw',
        code: 'R17-BOM-RAW',
        name: 'R17 raw material',
        stock: 0,
        cost: 6,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'r17-bom-output',
        code: 'R17-BOM-OUTPUT',
        name: 'R17 finished good',
        stock: 0,
      ));
      final bom = await store.inventory.createBillOfMaterials(
        name: 'R17 original BOM',
        outputProductId: 'r17-bom-output',
        outputQuantity: 2,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'r17-bom-raw',
            productName: 'R17 raw material',
            quantity: 2,
          ),
        ],
        requestId: 'r17-bom-create-1',
      );

      Future<BillOfMaterials> update({
        required String requestId,
        required String name,
        required double outputQuantity,
        required double componentQuantity,
      }) =>
          store.inventory.updateBillOfMaterials(
            id: bom.id,
            name: name,
            outputProductId: 'r17-bom-output',
            outputQuantity: outputQuantity,
            components: <BillOfMaterialsLine>[
              BillOfMaterialsLine(
                productId: 'r17-bom-raw',
                productName: 'ignored incoming label',
                quantity: componentQuantity,
              ),
            ],
            requestId: requestId,
          );

      final first = await update(
        requestId: 'r17-bom-edit-1',
        name: 'R17 revised BOM',
        outputQuantity: 4,
        componentQuantity: 5,
      );
      final replay = await update(
        requestId: 'r17-bom-edit-1',
        name: 'R17 revised BOM',
        outputQuantity: 4,
        componentQuantity: 5,
      );
      expect(first.name, 'R17 revised BOM');
      expect(replay.id, first.id);
      expect(await _eventCount(bom.id), 1);

      final distinct = await update(
        requestId: 'r17-bom-edit-2',
        name: 'R17 second valid edit',
        outputQuantity: 3,
        componentQuantity: 6,
      );
      expect(distinct.name, 'R17 second valid edit');
      expect(await _eventCount(bom.id), 2);
      final persisted = (await BusinessSqliteStore.readBillOfMaterials(
        SqliteMigrationManager.database!,
      )).singleWhere((item) => item.id == bom.id);
      expect(persisted.name, 'R17 second valid edit');
      expect(persisted.outputQuantity, 3);
      expect(persisted.components.single.quantity, 6);

      final pageSource =
          _source('lib/features/inventory/manufacturing_page_methods_02.dart');
      final writerSource = _source('lib/data/app_store_manufacturing.dart');
      expect(pageSource, contains('updateBillOfMaterials('));
      expect(
        pageSource,
        contains('await _submitManufacturingIntent((requestId) async {'),
      );
      expect(pageSource, contains('requestId: requestId,'));
      expect(writerSource, contains("_createIntentKey('bom_update', requestId)"));
      expect(writerSource, contains('_persistBusinessAndSync('));
      expect(
        writerSource,
        contains('_saveCreateIntent(sqliteDb, intentKey, fingerprint)'),
      );
    },
  );
}
