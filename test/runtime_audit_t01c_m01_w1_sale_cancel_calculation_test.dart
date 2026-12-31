import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'sale cancellation preserves invoice amount and offsets its posted journal lines',
    () async {
      const productId = 'm01-w1-sale-cancel-calculation-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-CANCEL-CALC',
          name: 'M01 W1 cancel calculation item',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w1-sale-cancel-calculation-supplier',
        supplierName: 'M01 W1 cancel calculation supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 cancel calculation item',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w1-sale-cancel-calculation-customer',
        customerName: 'M01 W1 cancel calculation customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 cancel calculation item',
            quantity: 2,
            unitPrice: 10,
          ),
        ],
      );
      expect(sale.subtotal, 20);
      expect(sale.invoiceTotal, 20);
      await store.commerce.cancelSale(sale.id);

      final db = SqliteMigrationManager.database!;
      final saleRow = await db.customSelect(
        'SELECT status, transaction_amount, base_amount, paid_amount '
        'FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(saleRow.read<String>('status'), 'Cancelled');
      expect(saleRow.read<double>('transaction_amount'), 20);
      expect(saleRow.read<double>('base_amount'), 20);
      expect(saleRow.read<double>('paid_amount'), 0);

      final journal = await db.customSelect(
        'SELECT je.id, je.reference_type, je.reference_id, '
        'je.reversed_entry_id, jl.account_id, jl.debit, jl.credit '
        'FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id '
        "WHERE je.deleted_at = '' AND je.status IN ('posted', 'reversed') "
        "AND (je.reference_type = 'sale' AND je.reference_id = ? "
        'OR je.reversed_entry_id IN (SELECT id FROM journal_entries '
        "WHERE reference_type = 'sale' AND reference_id = ?))",
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          Variable<String>(sale.id),
        ],
      ).get();
      expect(journal, isNotEmpty);
      final receivables =
          await AccountingService.resolveAccountRole('accounts_receivable');
      final revenue =
          await AccountingService.resolveAccountRole('sales_revenue');
      final cogs = await AccountingService.resolveAccountRole('cogs');
      final inventory =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      final originalEntryId = journal
          .singleWhere((row) => row.read<String>('reference_type') == 'sale')
          .read<String>('id');
      final originalByAccount = <String, (double, double)>{};
      final reversalByAccount = <String, (double, double)>{};
      for (final row in journal) {
        final accountId = row.read<String>('account_id');
        final debit = row.read<double>('debit');
        final credit = row.read<double>('credit');
        final target = row.read<String>('id') == originalEntryId
            ? originalByAccount
            : reversalByAccount;
        final current = target[accountId] ?? (0.0, 0.0);
        target[accountId] = (current.$1 + debit, current.$2 + credit);
      }
      expect(originalByAccount, <String, (double, double)>{
        receivables: (20, 0),
        revenue: (0, 20),
        cogs: (8, 0),
        inventory: (0, 8),
      });
      expect(reversalByAccount, <String, (double, double)>{
        receivables: (0, 20),
        revenue: (20, 0),
        cogs: (0, 8),
        inventory: (8, 0),
      });
    },
  );
}
