import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-SAL007-RETRY-IDEMPOTENCY repeating full return leaves one credit note and one stock restoration',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-sale-return-replay-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-SALE-RETURN-REPLAY',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-sale-return-replay-supplier',
        supplierName: 'M01 W2 sale return replay supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 sale return replay product',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w2-sale-return-replay-customer',
        customerName: 'M01 W2 sale return replay customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W2 sale return replay product',
            quantity: 2,
            unitPrice: 10,
          ),
        ],
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.saleReverse,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      final db = SqliteMigrationManager.database!;
      final stockBefore = await store.inventory.totalStockFromSqlite(productId);
      expect(stockBefore, 3);

      final first = await store.commerce.returnSale(sale.id);
      expect(first.items.single.quantity, 2);
      expect(await store.inventory.totalStockFromSqlite(productId), 5);
      final journalCountAfterFirst = await db.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'sale_return' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(first.id)],
      ).getSingle();
      final syncCountAfterFirst = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'sale' AND entity_id = ? AND operation = 'return'",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(
        store.commerce.creditNotes
            .where((note) => note.originalSaleId == sale.id),
        hasLength(1),
      );
      expect(journalCountAfterFirst.read<int>('count'), 1);
      expect(syncCountAfterFirst.read<int>('count'), 1);

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.saleReverse,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await expectLater(
        store.commerce.returnSale(sale.id),
        throwsStateError,
      );

      expect(await store.inventory.totalStockFromSqlite(productId), 5);
      expect(
        store.commerce.sales.singleWhere((item) => item.id == sale.id).status,
        'Returned',
      );
      final journalCountAfterReplay = await db.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'sale_return' AND status = 'posted' AND deleted_at = ''",
      ).getSingle();
      final syncCountAfterReplay = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'sale' AND entity_id = ? AND operation = 'return'",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(
        store.commerce.creditNotes
            .where((note) => note.originalSaleId == sale.id),
        hasLength(1),
      );
      expect(journalCountAfterReplay.read<int>('count'), 1);
      expect(syncCountAfterReplay.read<int>('count'), 1);
    },
  );
}
