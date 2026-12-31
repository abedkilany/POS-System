import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-PUR004-CALC received purchase quantity and journal total reconcile',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-purchase-calculation';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-PURCHASE-CALC',
          name: 'M01 W2 purchase calculation item',
          stock: 0,
          price: 9,
          cost: 4,
        ),
      );

      const quantity = 3.0;
      const unitCost = 7.0;
      const expectedTotal = quantity * unitCost;
      final purchase = await store.commerce.createPurchase(
        supplierId: 'm01-w2-purchase-calculation-supplier',
        supplierName: 'M01 W2 purchase calculation supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 purchase calculation item',
            quantity: quantity,
            unitCost: unitCost,
          ),
        ],
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );

      expect(purchase.subtotal, expectedTotal);
      expect(purchase.items, hasLength(1));
      expect(purchase.items.single.lineTotal, expectedTotal);
      expect(await store.inventory.totalStockFromSqlite(productId), quantity);

      final db = SqliteMigrationManager.database!;
      final persistedLines = await db.customSelect(
        'SELECT product_id, quantity, unit_cost '
        'FROM purchase_items WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      expect(persistedLines, hasLength(1));
      expect(persistedLines.single.read<String>('product_id'), productId);
      expect(persistedLines.single.read<double>('quantity'), quantity);
      expect(persistedLines.single.read<double>('unit_cost'), unitCost);
      final persistedTotal = await db.customSelect(
        'SELECT SUM(quantity * unit_cost) AS total '
        'FROM purchase_items WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect((persistedTotal.data['total'] as num).toDouble(), expectedTotal);

      final journal = await db.customSelect(
        "SELECT id FROM journal_entries "
        "WHERE reference_type = 'purchase' AND reference_id = ? "
        "AND status = 'posted' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final journalLines = await db.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines '
        'WHERE entry_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[
          Variable<String>(journal.read<String>('id')),
        ],
      ).get();
      final inventoryAccount =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      final payableAccount =
          await AccountingService.resolveAccountRole('accounts_payable');
      final inventoryDebit = journalLines
          .where((line) => line.read<String>('account_id') == inventoryAccount)
          .fold<double>(
            0,
            (sum, line) => sum + (line.data['debit'] as num).toDouble(),
          );
      final payableCredit = journalLines
          .where((line) => line.read<String>('account_id') == payableAccount)
          .fold<double>(
            0,
            (sum, line) => sum + (line.data['credit'] as num).toDouble(),
          );
      final debits = journalLines.fold<double>(
        0,
        (sum, line) => sum + (line.data['debit'] as num).toDouble(),
      );
      final credits = journalLines.fold<double>(
        0,
        (sum, line) => sum + (line.data['credit'] as num).toDouble(),
      );
      expect(inventoryDebit, expectedTotal);
      expect(payableCredit, expectedTotal);
      expect(debits, expectedTotal);
      expect(credits, expectedTotal);
    },
  );
}
