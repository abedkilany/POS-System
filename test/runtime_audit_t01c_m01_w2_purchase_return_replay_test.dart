import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/localized_domain_exception.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-PUR007-RETRY-IDEMPOTENCY replaying a full purchase return creates no second return',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-purchase-return-replay-product';
      const supplierId = 'm01-w2-purchase-return-replay-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-PURCHASE-RETURN-REPLAY',
          price: 12,
          cost: 6,
        ),
      );
      final source = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W2 purchase return replay supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 purchase return replay product',
            quantity: 2,
            unitCost: 6,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;

      Future<void> authorizeReturn() async {
        expect(
          await store.security.authorizeSensitiveAction(
            action: SensitiveAction.purchaseReverse,
            password: 'OwnerPass123',
          ),
          isTrue,
        );
      }

      Future<void> returnFullSourceLine(String reason) async {
        await store.commerce.createPurchaseReturn(
          sourcePurchaseId: source.id,
          items: <PurchaseItem>[
            PurchaseItem(
              sourceLineId: source.items.single.lineId,
              productId: productId,
              productName: 'M01 W2 purchase return replay product',
              quantity: 2,
              unitCost: 6,
            ),
          ],
          reason: reason,
        );
      }

      await authorizeReturn();
      await returnFullSourceLine('M01 W2 full return replay fixture');
      expect(await store.inventory.totalStockFromSqlite(productId), 0);
      final firstReturn = await db.customSelect(
        "SELECT id FROM purchases WHERE document_type = 'purchase_return' AND source_purchase_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).getSingle();
      final returnId = firstReturn.read<String>('id');
      final returnJournalCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'purchase_return' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(returnId)],
      ).getSingle();
      final stockMovementCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM stock_movements WHERE reference_id = ? AND movement_type = 'purchase_return' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(returnId)],
      ).getSingle();
      final supplierLedgerCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM account_transactions WHERE account_type = 'supplier' AND account_id = ? AND reference_id = ? AND transaction_type = 'purchaseReturn' AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>(supplierId),
          Variable<String>(returnId),
        ],
      ).getSingle();
      final syncCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'purchase' AND operation = 'create_return'",
      ).getSingle();
      expect(returnJournalCount.read<int>('count'), 1);
      expect(stockMovementCount.read<int>('count'), 1);
      expect(supplierLedgerCount.read<int>('count'), 1);
      expect(syncCount.read<int>('count'), 1);

      await authorizeReturn();
      await expectLater(
        returnFullSourceLine('M01 W2 retry of same full return'),
        throwsA(isA<LocalizedDomainException>()),
      );

      final returnsAfterReplay = await db.customSelect(
        "SELECT id FROM purchases WHERE document_type = 'purchase_return' AND source_purchase_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).get();
      expect(returnsAfterReplay.map((row) => row.read<String>('id')), <String>[returnId]);
      expect(await store.inventory.totalStockFromSqlite(productId), 0);
      expect(
        (await db.customSelect(
          "SELECT COUNT(*) AS count FROM stock_movements WHERE reference_id = ? AND movement_type = 'purchase_return' AND deleted_at = ''",
          variables: <Variable<Object>>[Variable<String>(returnId)],
        ).getSingle()).read<int>('count'),
        1,
      );
      expect(
        (await db.customSelect(
          "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'purchase_return' AND status = 'posted' AND deleted_at = ''",
        ).getSingle()).read<int>('count'),
        1,
      );
      expect(
        (await db.customSelect(
          "SELECT COUNT(*) AS count FROM account_transactions WHERE account_type = 'supplier' AND account_id = ? AND reference_id = ? AND transaction_type = 'purchaseReturn' AND deleted_at = ''",
          variables: <Variable<Object>>[
            Variable<String>(supplierId),
            Variable<String>(returnId),
          ],
        ).getSingle()).read<int>('count'),
        1,
      );
      expect(
        (await db.customSelect(
          "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'purchase' AND operation = 'create_return'",
        ).getSingle()).read<int>('count'),
        1,
      );
    },
  );
}
