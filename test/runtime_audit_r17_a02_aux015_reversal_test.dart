import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/maintenance/product_cost_repair_service.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  // Assigned case IDs: AUD-T01C-R17-A02-AUX015-REVERSAL
  // Assigned case IDs: AUD-T01C-R17-A02-AUX015-SYNC
  test(
    'AUD-T01C-R17-A02-AUX015-REVERSAL: repair posts a batch-linked balancing revaluation',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'r17-a02-aux015-product',
          code: 'R17-A02-AUX015',
          stock: 0,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'r17-a02-aux015-supplier',
        supplierName: 'R17 A02 AUX015 supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'r17-a02-aux015-product',
            productName: 'R17 A02 AUX015 product',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );

      final db = SqliteMigrationManager.database!;
      final batch = await db.customSelect(
        '''
        SELECT b.id
        FROM inventory_batches b
        INNER JOIN purchase_item_batch_allocations pba ON pba.batch_id = b.id
        WHERE b.product_id = ? AND b.source_type = 'purchase'
          AND b.deleted_at = ''
        LIMIT 1
        ''',
        variables: const <Variable<Object>>[
          Variable<String>('r17-a02-aux015-product'),
        ],
      ).getSingle();
      final batchId = batch.read<String>('id');
      await db.customStatement(
        'UPDATE inventory_batches SET unit_cost = 9 WHERE id = ?',
        <Object?>[batchId],
      );

      final result = await ProductCostRepairService(store).repair();
      expect(result.repairedBatches, 1);
      expect(result.postedRevaluations, 1);

      final entry = await db.customSelect(
        '''
        SELECT id, reference_id, reference_type, status
        FROM journal_entries
        WHERE reference_type = 'inventory_batch_revaluation'
          AND reference_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>('cost-repair-$batchId'),
        ],
      ).getSingle();
      final lines = await db.customSelect(
        'SELECT debit, credit FROM journal_lines WHERE entry_id = ?',
        variables: <Variable<Object>>[Variable<String>(entry.read<String>('id'))],
      ).get();
      final debit = lines.fold<double>(
        0,
        (sum, row) => sum + (row.data['debit'] as num).toDouble(),
      );
      final credit = lines.fold<double>(
        0,
        (sum, row) => sum + (row.data['credit'] as num).toDouble(),
      );

      expect(entry.read<String>('reference_id'), 'cost-repair-$batchId');
      expect(entry.read<String>('status'), 'posted');
      expect(debit, closeTo(25, 0.000001));
      expect(credit, closeTo(25, 0.000001));
      expect(lines, hasLength(2));

      final syncEvent = await db.customSelect(
        '''
        SELECT operation, payload_json
        FROM sync_events
        WHERE entity_type = 'product' AND entity_id = ?
        ORDER BY sequence DESC, created_at DESC
        LIMIT 1
        ''',
        variables: const <Variable<Object>>[
          Variable<String>('r17-a02-aux015-product'),
        ],
      ).getSingle();
      final syncPayload = jsonDecode(syncEvent.read<String>('payload_json'))
          as Map<String, dynamic>;
      expect(syncEvent.read<String>('operation'), 'update');
      expect(syncPayload['usdCost'], closeTo(4, 0.000001));
      expect(syncPayload['syncStatus'], 'pending');
    },
  );
}
