import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<double> _warehouseQuantity(
  String productId,
  String warehouseId,
) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COALESCE(SUM(quantity), 0) AS quantity FROM warehouse_inventory '
    'WHERE product_id = ? AND warehouse_id = ?',
    variables: <Variable<Object>>[
      Variable<String>(productId),
      Variable<String>(warehouseId),
    ],
  ).getSingle();
  return (row.data['quantity'] as num).toDouble();
}

Future<int> _count(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: vars,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<T> _afterSqliteRestart<T>(
  AppStore previous,
  Future<T> Function(AppStore reopened) verify,
) async {
  await previous.runtime.prepareForShutdown();
  await LocalDatabaseService.resetForTesting();
  await SqliteMigrationManager.initializeFreshSqlite();
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
  final reopened = AppStore();
  try {
    await reopened.runtime.initialize();
    await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);
    return await verify(reopened);
  } finally {
    await reopened.runtime.prepareForShutdown();
    reopened.dispose();
  }
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-INV018-RI-01 stable transfer request replays once while a new request transfers separately',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-transfer-manager',
          fullName: 'R17 Transfer Manager',
          username: 'r17-transfer-manager',
          passwordHash: '',
          roleId: 'r17-transfer-manager-role',
          extraPermissions: <String>{
            AppPermission.inventoryWarehousesManage,
            AppPermission.productsCreate,
            AppPermission.inventoryCorrectionsManage,
          },
        ),
        currentRole: 'r17-transfer-manager-role',
        permissions: const <String>{
          AppPermission.inventoryWarehousesManage,
          AppPermission.productsCreate,
          AppPermission.inventoryCorrectionsManage,
        },
        rememberLogin: false,
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'r17-transfer-replay-product',
          code: 'R17-TRANSFER-REPLAY',
          stock: 0,
        ),
      );
      final source = await store.inventory.createWarehouse(
        name: 'R17 replay source',
        code: 'R17-TRS',
      );
      final destination = await store.inventory.createWarehouse(
        name: 'R17 replay destination',
        code: 'R17-TRD',
      );
      await store.inventory.adjustStock(
        productId: 'r17-transfer-replay-product',
        warehouseId: source.id,
        quantityDelta: 10,
        reason: 'R17 transfer replay opening stock',
        operationReferenceId: 'AUD-T01C-R17-INV018-OPEN',
      );

      Future<void> grantTransferPermission(
        AppStore target, {
        String userId = 'r17-transfer-manager',
      }) =>
          target.security.applySessionUser(
            activeUser: AppUser(
              id: userId,
              fullName: 'R17 Transfer Manager',
              username: userId,
              passwordHash: '',
              roleId: '$userId-role',
              extraPermissions: <String>{
                AppPermission.inventoryWarehousesManage,
                AppPermission.productsCreate,
                AppPermission.inventoryCorrectionsManage,
              },
            ),
            currentRole: '$userId-role',
            permissions: const <String>{
              AppPermission.inventoryWarehousesManage,
              AppPermission.productsCreate,
              AppPermission.inventoryCorrectionsManage,
            },
            rememberLogin: false,
          );
      Future<WarehouseTransferOrder> transfer(
        AppStore target,
        String requestId,
      ) =>
          target.inventory.createWarehouseTransferOrder(
            fromWarehouseId: source.id,
            toWarehouseId: destination.id,
            items: const <WarehouseTransferOrderItem>[
              WarehouseTransferOrderItem(
                productId: 'r17-transfer-replay-product',
                productName: 'R17 transfer replay product',
                quantity: 2,
              ),
            ],
            notes: 'stable transfer replay',
            requestId: requestId,
          );

      const requestId = 'r17-transfer-request-1';
      final identity = store.runtime.identity;
      final pendingKey = 'pending_warehouse_transfer_v1_${identity.storeId}_'
          '${identity.branchId}_${identity.deviceId}_r17-transfer-manager';
      final pendingFingerprint = jsonEncode(<Object?>[
        source.id,
        destination.id,
        <Object?>[
          <Object?>[
            'r17-transfer-replay-product',
            2.0,
            'base',
            '',
            1.0,
          ],
        ],
        'stable transfer replay',
      ]);
      await LocalDatabaseService.setString(
        pendingKey,
        jsonEncode(<String, String>{
          'requestId': requestId,
          'fingerprint': pendingFingerprint,
        }),
      );
      final first = await transfer(store, requestId);
      final postRestart = await _afterSqliteRestart(store, (reopened) async {
        await grantTransferPermission(reopened);
        final pending = Map<String, dynamic>.from(
          jsonDecode(LocalDatabaseService.getString(pendingKey)!) as Map,
        );
        expect(pending['requestId'], requestId);
        expect(pending['fingerprint'], pendingFingerprint);

        final replay = await transfer(reopened, pending['requestId'] as String);
        expect(replay.id, first.id);
        expect(
          await _warehouseQuantity('r17-transfer-replay-product', source.id),
          8,
        );
        expect(
          await _warehouseQuantity(
            'r17-transfer-replay-product',
            destination.id,
          ),
          2,
        );
        expect(
          await _count(
            'warehouse_transfer_orders',
            'id = ? AND deleted_at = ?',
            <Variable<Object>>[
              Variable<String>(first.id),
              const Variable<String>(''),
            ],
          ),
          1,
        );
        expect(
          await _count(
            'stock_movements',
            'reference_id = ? AND deleted_at = ?',
            <Variable<Object>>[
              Variable<String>(first.id),
              const Variable<String>(''),
            ],
          ),
          2,
        );

        final distinct = await transfer(reopened, 'r17-transfer-request-2');
        expect(distinct.id, isNot(first.id));
        expect(
          await _warehouseQuantity('r17-transfer-replay-product', source.id),
          6,
        );
        expect(
          await _warehouseQuantity(
            'r17-transfer-replay-product',
            destination.id,
          ),
          4,
        );
        expect(
          await _count(
            'warehouse_transfer_orders',
            "from_warehouse_id = ? AND to_warehouse_id = ? AND deleted_at = ?",
            <Variable<Object>>[
              Variable<String>(source.id),
              Variable<String>(destination.id),
              const Variable<String>(''),
            ],
          ),
          2,
        );
        expect(
          await _count(
            'stock_movements',
            'movement_group_id = ? AND deleted_at = ?',
            <Variable<Object>>[
              Variable<String>(distinct.id),
              const Variable<String>(''),
            ],
          ),
          2,
        );

        await grantTransferPermission(
          reopened,
          userId: 'r17-transfer-other-manager',
        );
        final otherActorPendingKey =
            'pending_warehouse_transfer_v1_${identity.storeId}_'
            '${identity.branchId}_${identity.deviceId}_'
            'r17-transfer-other-manager';
        expect(LocalDatabaseService.getString(otherActorPendingKey), isNull);
        final otherActorOrder =
            await transfer(reopened, 'r17-transfer-other-request');
        expect(otherActorOrder.id, isNot(first.id));
        expect(otherActorOrder.id, isNot(distinct.id));
        expect(
          await _warehouseQuantity('r17-transfer-replay-product', source.id),
          4,
        );
        expect(
          await _warehouseQuantity(
            'r17-transfer-replay-product',
            destination.id,
          ),
          6,
        );
        expect(
          await _count(
            'warehouse_transfer_orders',
            "from_warehouse_id = ? AND to_warehouse_id = ? AND deleted_at = ?",
            <Variable<Object>>[
              Variable<String>(source.id),
              Variable<String>(destination.id),
              const Variable<String>(''),
            ],
          ),
          3,
        );
        return true;
      });
      expect(postRestart, isTrue);
    },
  );
}
