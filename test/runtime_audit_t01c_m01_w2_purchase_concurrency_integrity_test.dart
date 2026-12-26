import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-PUR004-CONCURRENCY each concurrent received purchase has linked stock and payable effects',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      const productId = 'm01-w2-pur004-concurrent-product';
      const supplierId = 'm01-w2-pur004-concurrent-supplier';
      const quantity = 2.0;
      const unitCost = 6.0;
      const total = quantity * unitCost;
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-PUR004-CONCURRENT',
          name: 'M01 W2 concurrent purchase product',
          stock: 0,
          price: 10,
          cost: unitCost,
        ),
      );

      final purchases = await Future.wait<Purchase>(<Future<Purchase>>[
        store.commerce.createPurchase(
          supplierId: supplierId,
          supplierName: 'M01 W2 concurrent supplier',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: productId,
              productName: 'M01 W2 concurrent purchase product',
              quantity: quantity,
              unitCost: unitCost,
            ),
          ],
          receiveNow: true,
          paymentStatus: 'credit',
          paymentMethod: 'Credit',
        ),
        store.commerce.createPurchase(
          supplierId: supplierId,
          supplierName: 'M01 W2 concurrent supplier',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: productId,
              productName: 'M01 W2 concurrent purchase product',
              quantity: quantity,
              unitCost: unitCost,
            ),
          ],
          receiveNow: true,
          paymentStatus: 'credit',
          paymentMethod: 'Credit',
        ),
      ]);

      expect(purchases.map((purchase) => purchase.id).toSet(), hasLength(2));
      expect(
        purchases.map((purchase) => purchase.purchaseNo).toSet(),
        hasLength(2),
      );
      expect(await store.inventory.totalStockFromSqlite(productId), 2 * quantity);

      for (final purchase in purchases) {
        final purchaseRow = await db.customSelect(
          'SELECT status, subtotal FROM purchases WHERE id = ? AND deleted_at = \'\'',
          variables: <Variable<Object>>[Variable<String>(purchase.id)],
        ).getSingle();
        expect(purchaseRow.read<String>('status'), 'Received');
        expect((purchaseRow.data['subtotal'] as num).toDouble(), total);

        final persistedItems = await db.customSelect(
          'SELECT product_id, quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
          variables: <Variable<Object>>[Variable<String>(purchase.id)],
        ).get();
        expect(persistedItems, hasLength(1));
        expect(persistedItems.single.read<String>('product_id'), productId);
        expect((persistedItems.single.data['quantity'] as num).toDouble(), quantity);
        expect((persistedItems.single.data['unit_cost'] as num).toDouble(), unitCost);

        final movements = await db.customSelect(
          "SELECT movement_type, quantity FROM stock_movements WHERE reference_id = ? AND deleted_at = ''",
          variables: <Variable<Object>>[Variable<String>(purchase.id)],
        ).get();
        expect(movements, hasLength(1));
        expect(movements.single.read<String>('movement_type'), 'purchase_receive');
        expect((movements.single.data['quantity'] as num).toDouble(), quantity);

        final journals = await db.customSelect(
          "SELECT id FROM journal_entries WHERE reference_type = 'purchase' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
          variables: <Variable<Object>>[Variable<String>(purchase.id)],
        ).get();
        expect(journals, hasLength(1));
        final journalLines = await db.customSelect(
          'SELECT debit, credit FROM journal_lines WHERE entry_id = ?',
          variables: <Variable<Object>>[
            Variable<String>(journals.single.read<String>('id')),
          ],
        ).get();
        expect(
          journalLines.fold<double>(
            0,
            (sum, line) => sum + (line.data['debit'] as num).toDouble(),
          ),
          total,
        );
        expect(
          journalLines.fold<double>(
            0,
            (sum, line) => sum + (line.data['credit'] as num).toDouble(),
          ),
          total,
        );

        final supplierRows = await db.customSelect(
          "SELECT debit, credit FROM account_transactions WHERE account_type = 'supplier' AND account_id = ? AND reference_id = ? AND transaction_type = 'purchaseInvoice' AND deleted_at = ''",
          variables: <Variable<Object>>[
            const Variable<String>(supplierId),
            Variable<String>(purchase.id),
          ],
        ).get();
        expect(supplierRows, hasLength(1));
        expect((supplierRows.single.data['debit'] as num).toDouble(), 0);
        expect((supplierRows.single.data['credit'] as num).toDouble(), total);
      }
    },
  );
}
