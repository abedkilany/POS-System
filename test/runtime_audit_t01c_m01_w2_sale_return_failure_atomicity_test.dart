import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-SAL007-FAILURE-ATOMICITY return journal failure preserves sale inventory and sync state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-sale-return-failure-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-SALE-RETURN-FAILURE',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-sale-return-failure-supplier',
        supplierName: 'M01 W2 sale return failure supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 sale return failure product',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w2-sale-return-failure-customer',
        customerName: 'M01 W2 sale return failure customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W2 sale return failure product',
            quantity: 2,
            unitPrice: 10,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      final saleBefore = await db.customSelect(
        'SELECT status, returned_amount, version FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final stockBefore = await store.inventory.totalStockFromSqlite(productId);
      expect(stockBefore, 3);
      final originalJournalCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'sale' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w2_fail_sale_return_journal
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'sale_return'
        BEGIN SELECT RAISE(ABORT, 'm01-w2 injected sale return journal failure'); END
        ''');

      await expectLater(
        store.commerce.returnSale(
          sale.id,
          returnedQuantities: const <String, double>{productId: 1},
        ),
        throwsA(anything),
      );

      final saleAfter = await db.customSelect(
        'SELECT status, returned_amount, version FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(saleAfter.data, saleBefore.data);
      expect(await store.inventory.totalStockFromSqlite(productId), stockBefore);
      final returnJournals = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'sale_return' AND deleted_at = ''",
      ).get();
      expect(returnJournals, isEmpty);
      final syncEvents = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'sale' AND entity_id = ? AND operation = 'return'",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(syncEvents.read<int>('count'), 0);
      final finalOriginalJournalCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'sale' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(
        finalOriginalJournalCount.read<int>('count'),
        originalJournalCount.read<int>('count'),
      );
      expect(store.commerce.creditNotes, isEmpty);
    },
  );
}
