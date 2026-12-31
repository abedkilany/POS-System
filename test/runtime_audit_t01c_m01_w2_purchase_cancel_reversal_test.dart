import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-PUR010-REVERSAL cancelling received credit purchase reverses stock payable and journal once',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-purchase-cancel-reversal-product';
      const supplierId = 'm01-w2-purchase-cancel-reversal-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-PURCHASE-CANCEL-REVERSAL',
          stock: 0,
          price: 14,
          cost: 6,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W2 purchase cancellation reversal supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 purchase cancellation reversal product',
            quantity: 2,
            unitCost: 6,
          ),
        ],
      );
      expect(await store.inventory.totalStockFromSqlite(productId), 2);
      final db = SqliteMigrationManager.database!;
      final original = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'purchase' AND reference_id = ? AND deleted_at = '' AND status = 'posted'",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final originalJournalId = original.read<String>('id');

      await store.commerce.cancelPurchase(
        purchase.id,
        reason: 'M01 W2 purchase cancellation reversal',
      );
      final cancelled = await db.customSelect(
        'SELECT status, reversal_applied FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(cancelled.read<String>('status'), 'Cancelled');
      expect(cancelled.read<int>('reversal_applied'), 1);
      expect(await store.inventory.totalStockFromSqlite(productId), 0);

      final supplierReversal = await db.customSelect(
        '''
        SELECT debit, credit, transaction_type
        FROM account_transactions
        WHERE account_type = 'supplier' AND account_id = ?
          AND reference_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(supplierId),
          Variable<String>(purchase.id),
        ],
      ).get();
      final cancellationEntry = supplierReversal.singleWhere(
        (row) => row.read<String>('transaction_type') == 'cancel',
      );
      expect((cancellationEntry.read<num>('debit')).toDouble(), 12);
      expect((cancellationEntry.read<num>('credit')).toDouble(), 0);
      final journals = await db.customSelect(
        '''
        SELECT id, reference_type, status, reversed_entry_id
        FROM journal_entries
        WHERE deleted_at = '' AND (id = ? OR reversed_entry_id = ?)
        ORDER BY id
        ''',
        variables: <Variable<Object>>[
          Variable<String>(originalJournalId),
          Variable<String>(originalJournalId),
        ],
      ).get();
      expect(journals, hasLength(2));
      expect(
        journals.map((row) => row.read<String>('status')),
        containsAll(<String>['reversed', 'posted']),
      );
      expect(
        journals
            .where((row) => row.read<String>('reversed_entry_id').isNotEmpty)
            .single
            .read<String>('reversed_entry_id'),
        originalJournalId,
      );

      await store.commerce.cancelPurchase(
        purchase.id,
        reason: 'duplicate M01 W2 cancellation',
      );
      final reversalCount = await db.customSelect(
        '''
        SELECT COUNT(*) AS count FROM journal_entries
        WHERE reversed_entry_id = ? AND deleted_at = '' AND status = 'posted'
        ''',
        variables: <Variable<Object>>[Variable<String>(originalJournalId)],
      ).getSingle();
      expect(reversalCount.read<int>('count'), 1);
      expect(await store.inventory.totalStockFromSqlite(productId), 0);
    },
  );
}
