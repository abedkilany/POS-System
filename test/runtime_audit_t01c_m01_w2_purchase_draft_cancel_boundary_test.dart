import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-PUR010-INVALID-BOUNDARY draft purchase cancellation is rejected without writes',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-purchase-draft-cancel-product';
      const supplierId = 'm01-w2-purchase-draft-cancel-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-PURCHASE-DRAFT-CANCEL',
          stock: 0,
          price: 14,
          cost: 7,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W2 draft cancellation supplier',
        receiveNow: false,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 purchase draft cancel product',
            quantity: 2,
            unitCost: 7,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      final before = await db.customSelect(
        'SELECT status, reversal_applied, total FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(before.read<String>('status').toLowerCase(), 'draft');
      expect((before.read<num>('total')).toDouble(), 14);
      final journalCount = await db.customSelect(
        'SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = \'purchase\' AND reference_id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final supplierTransactionsBefore = await db.customSelect(
        "SELECT COUNT(*) AS count FROM account_transactions WHERE account_type = 'supplier' AND account_id = ? AND reference_id = ?",
        variables: <Variable<Object>>[
          const Variable<String>(supplierId),
          Variable<String>(purchase.id),
        ],
      ).getSingle();
      expect(journalCount.read<int>('count'), 0);
      expect(supplierTransactionsBefore.read<int>('count'), 0);
      expect(await store.inventory.totalStockFromSqlite(productId), 0);

      await expectLater(
        store.commerce.cancelPurchase(
          purchase.id,
          reason: 'Draft cancellation must use delete',
        ),
        throwsA(isA<StateError>()),
      );

      final after = await db.customSelect(
        'SELECT status, reversal_applied, total FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(after.data, before.data);
      expect(await store.inventory.totalStockFromSqlite(productId), 0);
      final journalAfter = await db.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'purchase' AND reference_id = ?",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(journalAfter.read<int>('count'), 0);
      final cancellationEvents = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'cancel'",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(cancellationEvents.read<int>('count'), 0);
      final supplierTransactionsAfter = await db.customSelect(
        "SELECT COUNT(*) AS count FROM account_transactions WHERE account_type = 'supplier' AND account_id = ? AND reference_id = ?",
        variables: <Variable<Object>>[
          const Variable<String>(supplierId),
          Variable<String>(purchase.id),
        ],
      ).getSingle();
      expect(
        supplierTransactionsAfter.read<int>('count'),
        supplierTransactionsBefore.read<int>('count'),
      );
    },
  );
}
