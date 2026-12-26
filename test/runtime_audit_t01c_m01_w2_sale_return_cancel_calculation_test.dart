import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-SAL010-CALCULATION cancelling a one-unit return restores exact customer balance',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-sale-return-calc-product';
      const customerId = 'm01-w2-sale-return-calc-customer';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-SALE-RETURN-CALC',
          stock: 0,
          price: 5,
          cost: 2,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-sale-return-calc-supplier',
        supplierName: 'M01 W2 sale return calculation supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 sale return calculation product',
            quantity: 5,
            unitCost: 2,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W2 sale return calculation customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W2 sale return calculation product',
            quantity: 3,
            unitPrice: 5,
          ),
        ],
      );
      expect(sale.total, 15);
      await store.accounting.refreshFromSqlite();
      expect(store.accounting.accountBalance('customer', customerId), 15);

      final note = await store.commerce.returnSale(
        sale.id,
        returnedQuantities: const <String, double>{productId: 1},
      );
      await store.accounting.refreshFromSqlite();
      expect(note.items.single.quantity, 1);
      expect(note.items.single.lineTotal, 5);
      expect(store.accounting.accountBalance('customer', customerId), 10);
      expect(await store.inventory.totalStockFromSqlite(productId), 3);

      final cancelled = await store.commerce.cancelSaleReturn(
        creditNoteId: note.id,
        expectedVersion: note.version,
      );
      await store.accounting.refreshFromSqlite();
      expect(cancelled.status.toLowerCase(), 'cancelled');
      expect(store.accounting.accountBalance('customer', customerId), 15);
      expect(await store.inventory.totalStockFromSqlite(productId), 2);

      final lines = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT je.reference_type, je.reference_id, je.reversed_entry_id,
               jl.debit, jl.credit
        FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.deleted_at = '' AND je.status IN ('posted', 'reversed')
          AND (je.reference_id = ? OR je.reversed_entry_id IN (
            SELECT original.id FROM journal_entries original
            WHERE original.reference_type = 'sale_return'
              AND original.reference_id = ?
          ))
        ORDER BY je.id, jl.line_no
        ''',
        variables: <Variable<Object>>[
          Variable<String>(note.id),
          Variable<String>(note.id),
        ],
      ).get();
      final returnDebit = lines
          .where((row) =>
              row.read<String>('reference_type') == 'sale_return' &&
              row.read<String>('reference_id') == note.id)
          .fold<double>(
              0, (sum, row) => sum + row.read<num>('debit').toDouble());
      final returnCredit = lines
          .where((row) =>
              row.read<String>('reference_type') == 'sale_return' &&
              row.read<String>('reference_id') == note.id)
          .fold<double>(
              0, (sum, row) => sum + row.read<num>('credit').toDouble());
      final reversalDebit = lines
          .where((row) => row.read<String>('reversed_entry_id').isNotEmpty)
          .fold<double>(
              0, (sum, row) => sum + row.read<num>('debit').toDouble());
      final reversalCredit = lines
          .where((row) => row.read<String>('reversed_entry_id').isNotEmpty)
          .fold<double>(
              0, (sum, row) => sum + row.read<num>('credit').toDouble());
      expect(returnDebit, 5);
      expect(returnCredit, 5);
      expect(reversalDebit, 5);
      expect(reversalCredit, 5);
    },
  );
}
