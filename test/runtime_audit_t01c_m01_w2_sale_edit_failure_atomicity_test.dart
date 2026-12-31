import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-SAL005-FAILURE-ATOMICITY journal abort rolls posted sale edit back',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-sale-edit-failure-coffee',
          code: 'M01-W2-SALE-EDIT-FAILURE-COFFEE',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-sale-edit-failure-tea',
          code: 'M01-W2-SALE-EDIT-FAILURE-TEA',
          stock: 0,
          price: 20,
          cost: 6,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-sale-edit-failure-supplier',
        supplierName: 'M01 W2 sale edit failure supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'm01-w2-sale-edit-failure-coffee',
            productName: 'M01 W2 sale edit failure coffee',
            quantity: 5,
            unitCost: 4,
          ),
          PurchaseItem(
            productId: 'm01-w2-sale-edit-failure-tea',
            productName: 'M01 W2 sale edit failure tea',
            quantity: 3,
            unitCost: 6,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w2-sale-edit-failure-customer',
        customerName: 'M01 W2 sale edit failure customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'm01-w2-sale-edit-failure-coffee',
            productName: 'M01 W2 sale edit failure coffee',
            quantity: 2,
            unitPrice: 10,
          ),
          SaleItem(
            productId: 'm01-w2-sale-edit-failure-tea',
            productName: 'M01 W2 sale edit failure tea',
            quantity: 1,
            unitPrice: 20,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      final saleBefore = await db.customSelect(
        'SELECT id, version, total FROM sales WHERE id = ? AND deleted_at = \'\'',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final coffeeBefore = await store.inventory
          .totalStockFromSqlite('m01-w2-sale-edit-failure-coffee');
      final teaBefore = await store.inventory
          .totalStockFromSqlite('m01-w2-sale-edit-failure-tea');
      final journalBefore = await db.customSelect(
        'SELECT id, status, reversed_entry_id, reference_id FROM journal_entries WHERE reference_id = ? OR reference_id LIKE ? ORDER BY id',
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          Variable<String>('${sale.id}:sale_edit:%'),
        ],
      ).get();
      final syncBefore = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'sale' AND entity_id = ? AND operation = 'edit_repost'",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w2_fail_sale_edit_repost
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'sale'
          AND NEW.reference_id LIKE '${sale.id}:sale_edit:v%'
        BEGIN SELECT RAISE(ABORT, 'm01-w2 injected sale edit journal failure'); END
        ''');

      await expectLater(
        store.commerce.editPostedSale(
          saleId: sale.id,
          expectedVersion: sale.version,
          customerName: sale.customerName,
          customerId: sale.customerId,
          items: const <SaleItem>[
            SaleItem(
              productId: 'm01-w2-sale-edit-failure-coffee',
              productName: 'M01 W2 sale edit failure coffee',
              quantity: 1,
              unitPrice: 10,
            ),
          ],
        ),
        throwsA(anything),
      );

      final saleAfter = await db.customSelect(
        'SELECT id, version, total FROM sales WHERE id = ? AND deleted_at = \'\'',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(saleAfter.data, saleBefore.data);
      expect(
        await store.inventory
            .totalStockFromSqlite('m01-w2-sale-edit-failure-coffee'),
        coffeeBefore,
      );
      expect(
        await store.inventory
            .totalStockFromSqlite('m01-w2-sale-edit-failure-tea'),
        teaBefore,
      );
      final journalAfter = await db.customSelect(
        'SELECT id, status, reversed_entry_id, reference_id FROM journal_entries WHERE reference_id = ? OR reference_id LIKE ? ORDER BY id',
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          Variable<String>('${sale.id}:sale_edit:%'),
        ],
      ).get();
      expect(
        journalAfter.map((row) => row.data).toList(),
        journalBefore.map((row) => row.data).toList(),
      );
      final syncAfter = await db.customSelect(
        "SELECT COUNT(*) AS count FROM pending_sync_changes WHERE entity_type = 'sale' AND entity_id = ? AND operation = 'edit_repost'",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(syncAfter.read<int>('count'), syncBefore.read<int>('count'));
    },
  );
}
