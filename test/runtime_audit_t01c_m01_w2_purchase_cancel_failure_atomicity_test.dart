import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-PUR010-FAILURE-ATOMICITY reversal journal failure leaves received purchase intact',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-purchase-cancel-failure-product';
      const supplierId = 'm01-w2-purchase-cancel-failure-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-PURCHASE-CANCEL-FAILURE',
          stock: 0,
          price: 14,
          cost: 6,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W2 purchase cancellation failure supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 purchase cancellation failure product',
            quantity: 2,
            unitCost: 6,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      final before = await db.customSelect(
        'SELECT status, reversal_applied, total FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final originalJournal = await db.customSelect(
        "SELECT id, status FROM journal_entries WHERE reference_type = 'purchase' AND reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final stockBefore = await store.inventory.totalStockFromSqlite(productId);
      final supplierLedgerBefore = await db.customSelect(
        "SELECT COUNT(*) AS count FROM account_transactions WHERE account_type = 'supplier' AND account_id = ? AND reference_id = ?",
        variables: <Variable<Object>>[
          const Variable<String>(supplierId),
          Variable<String>(purchase.id),
        ],
      ).getSingle();
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w2_fail_purchase_cancel_reversal
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'purchase_reversal'
          AND NEW.reference_id = '${purchase.id}'
        BEGIN SELECT RAISE(ABORT, 'm01-w2 injected purchase reversal failure'); END
        ''');

      await expectLater(
        store.commerce.cancelPurchase(
          purchase.id,
          reason: 'M01 W2 injected purchase reversal failure',
        ),
        throwsA(anything),
      );

      final after = await db.customSelect(
        'SELECT status, reversal_applied, total FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(after.data, before.data);
      expect(await store.inventory.totalStockFromSqlite(productId), stockBefore);
      final reversalJournals = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'purchase_reversal' AND reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      expect(reversalJournals, isEmpty);
      final originalStillPosted = await db.customSelect(
        'SELECT status FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(originalJournal.read<String>('id')),
        ],
      ).getSingle();
      expect(originalStillPosted.read<String>('status'), 'posted');
      final supplierLedgerAfter = await db.customSelect(
        "SELECT COUNT(*) AS count FROM account_transactions WHERE account_type = 'supplier' AND account_id = ? AND reference_id = ?",
        variables: <Variable<Object>>[
          const Variable<String>(supplierId),
          Variable<String>(purchase.id),
        ],
      ).getSingle();
      expect(
        supplierLedgerAfter.read<int>('count'),
        supplierLedgerBefore.read<int>('count'),
      );
      final cancelEvents = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'cancel'",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(cancelEvents.read<int>('count'), 0);
    },
  );
}
