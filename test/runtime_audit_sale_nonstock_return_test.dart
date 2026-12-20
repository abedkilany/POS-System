import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'service-level no-stock return credits the customer without restoring inventory (R01)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      const productId = 'audit-nonstock-return-product';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'AUD-NONSTOCK-RETURN',
        stock: 0,
        price: 10,
        cost: 4,
      ));
      await store.commerce.createPurchase(
        supplierId: 'audit-nonstock-return-supplier',
        supplierName: 'Audit no-stock return supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'No-stock return item',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'audit-nonstock-return-customer',
        customerName: 'Audit no-stock return customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'No-stock return item',
            quantity: 2,
            unitPrice: 10,
            unitCost: 4,
          ),
        ],
      );
      final before = await store.inventory.totalStockFromSqlite(productId);
      final note = await store.commerce.returnSale(
        sale.id,
        restoreStock: false,
      );
      final after = await store.inventory.totalStockFromSqlite(productId);
      final database = SqliteMigrationManager.database!;
      final returnMoves = await database.customSelect(
        '''
        SELECT COUNT(*) AS count
        FROM stock_movements
        WHERE movement_group_id = ? AND movement_type = 'sale_return'
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>(note.operationReferenceId),
        ],
      ).getSingle();
      final customerCredits = await database.customSelect(
        '''
        SELECT debit, credit
        FROM account_transactions
        WHERE transaction_type = 'saleReturn'
          AND reference_id = ? AND account_type = 'customer'
          AND account_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          Variable<String>(sale.customerId),
        ],
      ).get();
      final journal = await database.customSelect(
        '''
        SELECT COUNT(DISTINCT je.id) AS count,
               COALESCE(SUM(jl.debit), 0) AS debit,
               COALESCE(SUM(jl.credit), 0) AS credit
        FROM journal_entries je
        INNER JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'sale_return'
          AND je.reference_id = ? AND je.status = 'posted'
          AND je.deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(note.id)],
      ).getSingle();
      expect(note.amount, 20);
      expect(after, before);
      expect(returnMoves.read<int>('count'), 0);
      expect(customerCredits, hasLength(1));
      expect((customerCredits.single.data['debit'] as num).toDouble(), 0);
      expect((customerCredits.single.data['credit'] as num).toDouble(), 20);
      expect((journal.data['count'] as num).toInt(), 1);
      expect((journal.data['debit'] as num).toDouble(), 28);
      expect((journal.data['credit'] as num).toDouble(), 28);
    },
  );
}
