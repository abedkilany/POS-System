import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/credit_note.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'concurrent sale returns cannot credit or restore more than the sold quantity (R02)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'audit-sale-return-race-product';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'AUD-SALE-RETURN-RACE',
        name: 'Sale return race probe',
        stock: 0,
        price: 10,
        cost: 4,
      ));
      await store.commerce.createPurchase(
        supplierId: 'audit-sale-return-race-supplier',
        supplierName: 'Sale return race supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'Sale return race probe',
            quantity: 1,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'audit-sale-return-race-customer',
        customerName: 'Sale return race customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'Sale return race probe',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );

      Future<Object> attemptReturn() async {
        try {
          return await store.commerce.returnSale(
            sale.id,
            returnedQuantities: const <String, double>{productId: 1},
          );
        } catch (error) {
          return error;
        }
      }

      final outcomes = await Future.wait<Object>(<Future<Object>>[
        attemptReturn(),
        attemptReturn(),
      ]);
      final successfulReturns = outcomes.whereType<CreditNote>().toList();
      expect(successfulReturns, hasLength(1));
      expect(
        await store.inventory.totalStockFromSqlite(productId),
        1,
        reason: 'Only the one sold unit may be restored.',
      );

      final db = SqliteMigrationManager.database!;
      final customerCredit = await db.customSelect(
        '''
        SELECT COALESCE(SUM(credit), 0) AS amount
        FROM account_transactions
        WHERE transaction_type = 'saleReturn'
          AND reference_id = ? AND account_type = 'customer'
          AND account_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          Variable<String>(sale.customerId),
        ],
      ).getSingle();
      final postedReturns = await db.customSelect(
        '''
        SELECT COUNT(*) AS count, COALESCE(SUM(jl.debit), 0) AS debit,
               COALESCE(SUM(jl.credit), 0) AS credit
        FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'sale_return'
          AND je.status = 'posted' AND je.deleted_at = ''
          AND je.reference_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>(successfulReturns.single.id),
        ],
      ).getSingle();
      expect((customerCredit.data['amount'] as num).toDouble(), 10);
      expect((postedReturns.data['count'] as num).toInt(), 4);
      expect((postedReturns.data['debit'] as num).toDouble(), 14);
      expect((postedReturns.data['credit'] as num).toDouble(), 14);
    },
  );
}
