import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-PUR001-REVERSAL draft creation then owner delete retains only linked tombstone and lifecycle evidence',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const supplierId = 'm01-w2-pur001-reversal-supplier';
      const productId = 'm01-w2-pur001-reversal-product';
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W2 draft reversal supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-PUR001-REVERSAL',
          name: 'M01 W2 draft reversal product',
          stock: 0,
          price: 12,
          cost: 5,
        ),
      );
      final db = SqliteMigrationManager.database!;

      Future<Map<String, int>> operationalRows() async {
        final counts = <String, int>{};
        for (final table in <String>[
          'inventory_batches',
          'stock_movements',
          'journal_entries',
          'account_transactions',
          'cash_ledger_transactions',
        ]) {
          final row = await db
              .customSelect('SELECT COUNT(*) AS n FROM $table')
              .getSingle();
          counts[table] = (row.data['n'] as num).toInt();
        }
        return counts;
      }

      final beforeOperationalRows = await operationalRows();
      final created = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W2 draft reversal supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            lineId: 'm01-w2-pur001-reversal-line',
            productId: productId,
            productName: 'M01 W2 draft reversal product',
            quantity: 2,
            unitCost: 7,
          ),
        ],
        receiveNow: false,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );
      expect(created.isDraft, isTrue);
      expect(await operationalRows(), beforeOperationalRows);

      final createdRow = await db.customSelect(
        'SELECT id, status, deleted_at, is_deleted FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(created.id)],
      ).getSingle();
      expect(createdRow.read<String>('id'), created.id);
      expect(createdRow.read<String>('status'), 'Draft');
      expect(createdRow.read<String>('deleted_at'), '');
      expect(createdRow.read<bool>('is_deleted'), isFalse);

      await store.commerce.deleteDraftPurchase(created.id);
      await AuditLogger.flushPending();

      final tombstone = await db.customSelect(
        'SELECT id, status, deleted_at, is_deleted FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(created.id)],
      ).getSingle();
      expect(tombstone.read<String>('id'), created.id);
      expect(tombstone.read<String>('status'), 'Draft');
      expect(tombstone.read<String>('deleted_at'), isNotEmpty);
      expect(tombstone.read<bool>('is_deleted'), isTrue);
      final activeDraftCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM purchases WHERE id = ? AND deleted_at = '' AND is_deleted = 0",
        variables: <Variable<Object>>[Variable<String>(created.id)],
      ).getSingle();
      expect(activeDraftCount.read<int>('n'), 0);

      final retainedLines = await db.customSelect(
        'SELECT purchase_id, product_id, quantity, unit_cost '
        'FROM purchase_items WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(created.id)],
      ).get();
      expect(retainedLines, hasLength(1));
      expect(retainedLines.single.read<String>('purchase_id'), created.id);
      expect(retainedLines.single.read<String>('product_id'), productId);
      expect((retainedLines.single.read<num>('quantity')).toDouble(), 2);
      expect((retainedLines.single.read<num>('unit_cost')).toDouble(), 7);

      final syncRows = await db.customSelect(
        '''
        SELECT operation, entity_id FROM sync_events
        WHERE entity_type = 'purchase' AND entity_id = ?
        ORDER BY sequence, created_at
        ''',
        variables: <Variable<Object>>[Variable<String>(created.id)],
      ).get();
      expect(
        syncRows.map((row) => row.read<String>('operation')),
        <String>['create', 'delete'],
      );
      expect(
        syncRows.map((row) => row.read<String>('entity_id')),
        <String>[created.id, created.id],
      );

      final deleteAudits = await db.customSelect(
        '''
        SELECT entity_type, entity_id, action, summary FROM audit_logs
        WHERE entity_type = 'purchase' AND entity_id = ? AND action = 'delete'
        ''',
        variables: <Variable<Object>>[Variable<String>(created.id)],
      ).get();
      expect(deleteAudits, hasLength(1));
      expect(deleteAudits.single.read<String>('entity_id'), created.id);
      expect(deleteAudits.single.read<String>('summary'), 'Draft purchase deleted');

      expect(await operationalRows(), beforeOperationalRows);
    },
  );
}
