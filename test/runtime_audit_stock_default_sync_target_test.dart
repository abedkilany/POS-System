import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/stock_transaction_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/stock_movement.dart';
import 'package:ventio/models/warehouse.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'omitted stock movement target follows the service configured default',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-r47-product',
          code: 'AUD-R47',
          stock: 0,
        ),
      );
      final identity = store.runtime.identity;
      final db = SqliteMigrationManager.database!;

      for (final target in <String>['local', 'host']) {
        final operationId = 'audit-r47-$target';
        final service = StockTransactionService(
          db,
          deviceId: identity.deviceId,
          defaultStoreId: identity.storeId,
          defaultBranchId: identity.branchId,
          defaultSyncTarget: target,
        );
        await service.recordMovementsAtomically(
          operationType: 'audit_adjustment',
          documentType: 'inventory_adjustment',
          documentId: operationId,
          movementGroupId: '$operationId-group',
          idempotencyKey: '$operationId-key',
          storeId: identity.storeId,
          branchId: identity.branchId,
          deviceId: identity.deviceId,
          movements: <StockMovement>[
            StockMovement(
              id: '$operationId-movement',
              productId: 'audit-r47-product',
              productName: 'R47 target fixture',
              type: 'adjustment_in',
              quantity: 1,
              date: DateTime.utc(2026, 8, 1),
              warehouseId: Warehouse.defaultId,
              movementGroupId: '$operationId-group',
              idempotencyKey: '$operationId-movement-key',
            ),
          ],
        );

        final event = await db.customSelect(
          'SELECT is_synced FROM sync_events WHERE id = ?',
          variables: <Variable<Object>>[
            Variable<String>('$operationId-movement'),
          ],
        ).getSingle();
        final queue = await db.customSelect(
          'SELECT target FROM sync_queue WHERE change_id = ?',
          variables: <Variable<Object>>[
            Variable<String>('$operationId-movement'),
          ],
        ).get();

        if (target == 'local') {
          expect(event.read<int>('is_synced'), 1);
          expect(queue, isEmpty);
        } else {
          expect(event.read<int>('is_synced'), 0);
          expect(queue, hasLength(1));
          expect(queue.single.read<String>('target'), 'host');
        }
      }
    },
  );
}
