import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-010-N-01 expiry adjustment reversal restores batch stock and links journal reversal',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w1-inv010-reversal-product';
      const openingReference = 'M02-W1-INV010-OPEN';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W1-INV010',
          name: 'INV-010 expiry adjustment product',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W1 expiry reversal warehouse',
        code: 'M02-W1-INV010',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'expiry reversal opening balance',
        operationReferenceId: openingReference,
      );
      final database = SqliteMigrationManager.database!;
      final batch = await database.customSelect(
        '''SELECT id FROM inventory_batches
           WHERE source_id = ? AND deleted_at = ''
           ORDER BY id LIMIT 1''',
        variables: const <Variable<Object>>[
          Variable<String>(openingReference),
        ],
      ).getSingle();
      final batchId = batch.read<String>('id');
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-inv010-corrections',
          fullName: 'Inventory correction operator',
          username: 'm02-w1-inv010-corrections',
          passwordHash: '',
          roleId: 'm02-w1-inv010-corrections-role',
        ),
        currentRole: 'Inventory correction operator',
        permissions: const <String>{AppPermission.inventoryCorrectionsManage},
        rememberLogin: false,
      );

      await store.inventory.adjustExpiryBatchStock(
        productId: productId,
        warehouseId: warehouse.id,
        batchId: batchId,
        quantityDelta: -2,
        reason: 'two expired units disposed',
        adjustmentCategory: 'expired',
      );
      final original = (await BusinessSqliteStore.readStockMovements(database))
          .singleWhere(
        (movement) => movement.batchId == batchId && movement.quantity == -2,
      );
      expect(await store.inventory.totalStockFromSqlite(productId), 3);
      final activeWasteJournalBefore = await database.customSelect(
        '''SELECT id FROM journal_entries
           WHERE reference_type = 'inventory_waste' AND reference_id = ?
             AND deleted_at = '' AND status = 'posted' ''',
        variables: <Variable<Object>>[
          Variable<String>(original.movementGroupId),
        ],
      ).get();
      expect(activeWasteJournalBefore, hasLength(1));

      await store.inventory.reverseExpiryBatchAdjustment(original.id);

      expect(await store.inventory.totalStockFromSqlite(productId), 5);
      final movements = await BusinessSqliteStore.readStockMovements(database);
      final reversal = movements.singleWhere(
        (movement) => movement.reversalOfMovementId == original.id,
      );
      expect(reversal.quantity, 2);
      expect(reversal.batchId, batchId);
      expect(reversal.sourceMovementId, original.id);
      final activeWasteJournalAfter = await database.customSelect(
        '''SELECT id FROM journal_entries
           WHERE reference_type = 'inventory_waste' AND reference_id = ?
             AND deleted_at = '' AND status = 'posted' ''',
        variables: <Variable<Object>>[
          Variable<String>(original.movementGroupId),
        ],
      ).get();
      expect(activeWasteJournalAfter, isEmpty);
      final journalReversal = await database.customSelect(
        '''SELECT id, status FROM journal_entries
           WHERE reversed_entry_id = ? AND deleted_at = '' ''',
        variables: <Variable<Object>>[
          Variable<String>(activeWasteJournalBefore.single.read<String>('id')),
        ],
      ).getSingle();
      expect(journalReversal.read<String>('status'), 'posted');
      final syncReversal = await database.customSelect(
        '''SELECT payload_json FROM sync_events
           WHERE entity_type = 'stock_movement' AND entity_id = ?
             AND operation = 'reverse_expiry_batch' ''',
        variables: <Variable<Object>>[Variable<String>(reversal.id)],
      ).getSingle();
      expect(syncReversal.read<String>('payload_json'), contains(original.id));
    },
  );
}
