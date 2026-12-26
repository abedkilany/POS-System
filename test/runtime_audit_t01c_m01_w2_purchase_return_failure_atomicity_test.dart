import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-PUR007-FAILURE-ATOMICITY purchase return journal failure preserves source, stock, and queue',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-purchase-return-failure-product';
      const supplierId = 'm01-w2-purchase-return-failure-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-PURCHASE-RETURN-FAILURE',
          stock: 0,
          price: 14,
          cost: 6,
        ),
      );
      final source = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W2 purchase return failure supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 purchase return failure product',
            quantity: 2,
            unitCost: 6,
          ),
        ],
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.purchaseReverse,
          password: 'OwnerPass123',
        ),
        isTrue,
      );

      final db = SqliteMigrationManager.database!;
      final sourceBefore = await db.customSelect(
        'SELECT status, total FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).getSingle();
      final stockBefore = await store.inventory.totalStockFromSqlite(productId);
      final syncBefore = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'purchase' AND operation = 'create_return'",
      ).getSingle();
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w2_fail_purchase_return_journal
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'purchase_return'
        BEGIN SELECT RAISE(ABORT, 'm01-w2 injected purchase return journal failure'); END
        ''');

      await expectLater(
        store.commerce.createPurchaseReturn(
          sourcePurchaseId: source.id,
          items: <PurchaseItem>[
            PurchaseItem(
              sourceLineId: source.items.single.lineId,
              productId: productId,
              productName: 'M01 W2 purchase return failure product',
              quantity: 1,
              unitCost: 6,
            ),
          ],
          reason: 'M01 W2 injected purchase return journal failure',
        ),
        throwsA(anything),
      );

      final sourceAfter = await db.customSelect(
        'SELECT status, total FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).getSingle();
      expect(source.status, 'Received');
      expect(sourceAfter.data, sourceBefore.data);
      expect(await store.inventory.totalStockFromSqlite(productId), stockBefore);
      expect(
        await db.customSelect(
          "SELECT id FROM purchases WHERE document_type = 'purchase_return' AND source_purchase_id = ? AND deleted_at = ''",
          variables: <Variable<Object>>[Variable<String>(source.id)],
        ).get(),
        isEmpty,
      );
      expect(
        await db.customSelect(
          "SELECT id FROM journal_entries WHERE reference_type = 'purchase_return' AND status = 'posted' AND deleted_at = ''",
        ).get(),
        isEmpty,
      );
      final syncAfter = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'purchase' AND operation = 'create_return'",
      ).getSingle();
      expect(syncAfter.read<int>('count'), syncBefore.read<int>('count'));
    },
  );
}
