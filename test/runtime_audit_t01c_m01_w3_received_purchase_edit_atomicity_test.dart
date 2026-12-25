import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'received purchase edit rolls back when replacement receipt insert fails',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final database = SqliteMigrationManager.database!;
      const productId = 'm01-w3-received-purchase-atomic-product';
      const supplierId = 'm01-w3-received-purchase-atomic-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-REC-PUR-ATOMIC',
          name: 'M01 W3 received atomic product',
          stock: 0,
          price: 17,
          cost: 6,
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W3 received atomic supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W3 received atomic supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W3 received atomic product',
            quantity: 4,
            unitCost: 6,
          ),
        ],
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );
      expect(await store.inventory.totalStockFromSqlite(productId), 4);
      final movementsBefore = await database.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements WHERE reference_id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final journalRowsBefore = await database.customSelect(
        'SELECT COUNT(*) AS n FROM journal_entries WHERE reference_id LIKE ?',
        variables: <Variable<Object>>[Variable<String>('${purchase.id}%')],
      ).getSingle();
      final transactionRowsBefore = await database.customSelect(
        'SELECT COUNT(*) AS n FROM account_transactions WHERE reference_id LIKE ?',
        variables: <Variable<Object>>[Variable<String>('${purchase.id}%')],
      ).getSingle();
      final syncRowsBefore = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'purchase' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();

      await database.customStatement('''
        CREATE TRIGGER m01_w3_reject_received_purchase_repost
        BEFORE INSERT ON stock_movements
        WHEN NEW.reference_id = '${purchase.id}'
          AND NEW.movement_type = 'purchase_receive'
          AND NEW.reason = 'Purchase edited and reposted'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W3 injected purchase repost failure');
        END
      ''');

      await expectLater(
        store.commerce.updatePurchaseDraft(
          purchaseId: purchase.id,
          expectedVersion: purchase.version,
          supplierId: supplierId,
          supplierName: 'M01 W3 received atomic supplier',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: productId,
              productName: 'M01 W3 received atomic product',
              quantity: 5,
              unitCost: 6,
            ),
          ],
        ),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains(
              'M01 W3 injected purchase repost failure',
            ),
          ),
        ),
      );

      final persistedPurchase = await database.customSelect(
        'SELECT status, version FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final persistedLine = await database.customSelect(
        'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final movementsAfter = await database.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements WHERE reference_id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final journalRowsAfter = await database.customSelect(
        'SELECT COUNT(*) AS n FROM journal_entries WHERE reference_id LIKE ?',
        variables: <Variable<Object>>[Variable<String>('${purchase.id}%')],
      ).getSingle();
      final transactionRowsAfter = await database.customSelect(
        'SELECT COUNT(*) AS n FROM account_transactions WHERE reference_id LIKE ?',
        variables: <Variable<Object>>[Variable<String>('${purchase.id}%')],
      ).getSingle();
      final syncRowsAfter = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'purchase' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();

      expect(persistedPurchase.read<String>('status'), purchase.status);
      expect(persistedPurchase.read<int>('version'), purchase.version);
      expect(persistedLine.read<double>('quantity'), 4);
      expect(persistedLine.read<double>('unit_cost'), 6);
      expect(movementsAfter.read<int>('n'), movementsBefore.read<int>('n'));
      expect(journalRowsAfter.read<int>('n'), journalRowsBefore.read<int>('n'));
      expect(
        transactionRowsAfter.read<int>('n'),
        transactionRowsBefore.read<int>('n'),
      );
      expect(syncRowsAfter.read<int>('n'), syncRowsBefore.read<int>('n'));
      expect(await store.inventory.totalStockFromSqlite(productId), 4);
      expect(
        store.commerce.purchases.singleWhere((row) => row.id == purchase.id).version,
        purchase.version,
      );
    },
  );
}
