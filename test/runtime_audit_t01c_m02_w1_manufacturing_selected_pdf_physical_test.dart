import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/manufacturing_pdf_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-MFG-012-PH-01 selected order output reads persisted order and BOM without writes',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const rawId = 'm02-w1-mfg012-raw';
      const outputId = 'm02-w1-mfg012-output';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: rawId,
          code: 'M02-W1-MFG012-R',
          name: 'MFG-012 physical raw item',
          stock: 0,
          cost: 3,
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: outputId,
          code: 'M02-W1-MFG012-O',
          name: 'MFG-012 physical finished item',
          stock: 0,
        ),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-mfg012-operator',
          fullName: 'Manufacturing operator',
          username: 'm02-w1-mfg012-operator',
          passwordHash: '',
          roleId: 'm02-w1-mfg012-operator-role',
        ),
        currentRole: 'Manufacturing operator',
        permissions: const <String>{
          AppPermission.inventoryManufacturingManage,
          AppPermission.inventoryWarehousesManage,
        },
        rememberLogin: false,
      );
      final bom = await store.inventory.createBillOfMaterials(
        name: 'MFG-012 physical report recipe',
        outputProductId: outputId,
        outputQuantity: 2,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: rawId,
            productName: 'MFG-012 physical raw item',
            quantity: 3,
            unitCost: 3,
          ),
        ],
      );
      final rawWarehouse = await store.inventory.createWarehouse(
        name: 'MFG-012 physical raw warehouse',
        code: 'M02-W1-MFG012-R',
      );
      final finishedWarehouse = await store.inventory.createWarehouse(
        name: 'MFG-012 physical finished warehouse',
        code: 'M02-W1-MFG012-O',
      );
      final createdOrder = await store.inventory.startManufacturingOrder(
        bomId: bom.id,
        quantity: 4,
        rawMaterialsWarehouseId: rawWarehouse.id,
        finishedGoodsWarehouseId: finishedWarehouse.id,
      );
      final database = SqliteMigrationManager.database!;
      final orderRowsBefore = await database.customSelect(
        '''SELECT id, bom_id, status, quantity FROM manufacturing_orders
           WHERE id = ? AND deleted_at = '' ''',
        variables: <Variable<Object>>[Variable<String>(createdOrder.id)],
      ).get();
      expect(orderRowsBefore, hasLength(1));
      final movementCountBefore = await database.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements',
      ).getSingle();
      final syncCountBefore = await database.customSelect(
        '''SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'manufacturing_order' AND entity_id = ?''',
        variables: <Variable<Object>>[Variable<String>(createdOrder.id)],
      ).getSingle();

      final persistedOrder = (await BusinessSqliteStore.readManufacturingOrders(
        database,
      )).singleWhere((order) => order.id == createdOrder.id);
      final persistedBom = (await BusinessSqliteStore.readBillOfMaterials(
        database,
      )).singleWhere((item) => item.id == bom.id);
      expect(persistedOrder.status, 'in_progress');
      expect(persistedOrder.quantity, 4);
      expect(persistedBom.components.single.quantity, 3);
      final report = await ManufacturingPdfService.buildManufacturingOrdersPdf(
        orders: <ManufacturingOrder>[persistedOrder],
        bomsById: <String, BillOfMaterials>{persistedBom.id: persistedBom},
        includeDetails: true,
        profile: store.runtime.profile,
      );

      expect(report.length, greaterThan(100));
      expect(String.fromCharCodes(report.take(5)), '%PDF-');
      final orderRowsAfter = await database.customSelect(
        '''SELECT id, bom_id, status, quantity FROM manufacturing_orders
           WHERE id = ? AND deleted_at = '' ''',
        variables: <Variable<Object>>[Variable<String>(createdOrder.id)],
      ).get();
      expect(orderRowsAfter, hasLength(1));
      expect(orderRowsAfter.single.read<String>('id'), createdOrder.id);
      expect(orderRowsAfter.single.read<String>('bom_id'), bom.id);
      expect(orderRowsAfter.single.read<String>('status'), 'in_progress');
      expect(orderRowsAfter.single.read<double>('quantity'), 4);
      final movementCountAfter = await database.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements',
      ).getSingle();
      final syncCountAfter = await database.customSelect(
        '''SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'manufacturing_order' AND entity_id = ?''',
        variables: <Variable<Object>>[Variable<String>(createdOrder.id)],
      ).getSingle();
      expect(
        movementCountAfter.read<int>('n'),
        movementCountBefore.read<int>('n'),
      );
      expect(
        syncCountAfter.read<int>('n'),
        syncCountBefore.read<int>('n'),
      );
    },
  );
}
