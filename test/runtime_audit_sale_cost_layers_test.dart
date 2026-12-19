import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/product_costing.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<List<Map<String, Object?>>> _journalLines(
  String referenceType,
  String referenceId,
) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT jl.account_id, jl.debit, jl.credit
    FROM journal_lines jl
    INNER JOIN journal_entries je ON je.id = jl.entry_id
    WHERE je.reference_type = ? AND je.reference_id = ?
      AND je.status = 'posted' AND je.deleted_at = ''
    ORDER BY jl.line_no
    ''',
    variables: <Variable<Object>>[
      Variable<String>(referenceType),
      Variable<String>(referenceId),
    ],
  ).get();
  return rows
      .map((row) => Map<String, Object?>.from(row.data))
      .toList(growable: false);
}

double _amount(
  List<Map<String, Object?>> lines,
  String accountId,
  String side,
) =>
    lines
        .where((line) => line['account_id']?.toString() == accountId)
        .fold<double>(
          0,
          (sum, line) => sum + (line[side] as num).toDouble(),
        );

Future<double> _batchBalance(String batchId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT COALESCE(SUM(quantity), 0) AS quantity
    FROM inventory_batch_balances
    WHERE batch_id = ?
    ''',
    variables: <Variable<Object>>[Variable<String>(batchId)],
  ).getSingle();
  return (row.data['quantity'] as num).toDouble();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'sale and return use frozen Unified Batch costs in stock and journals',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-cost-layer-product',
          code: 'AUD-COST-LAYER',
          stock: 0,
          price: 10,
          cost: 3,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'audit-cost-layer-supplier',
        supplierName: 'Audit cost layer supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'audit-cost-layer-product',
            productName: 'Cost layer product',
            quantity: 2,
            unitCost: 3,
          ),
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await store.commerce.createPurchase(
        supplierId: 'audit-cost-layer-supplier',
        supplierName: 'Audit cost layer supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'audit-cost-layer-product',
            productName: 'Cost layer product',
            quantity: 4,
            unitCost: 7,
          ),
        ],
      );
      expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.batch);

      final sale = await store.commerce.createSale(
        customerId: 'audit-cost-layer-customer',
        customerName: 'Audit cost layer customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'audit-cost-layer-product',
            productName: 'Cost layer product',
            quantity: 3,
            unitPrice: 10,
          ),
        ],
      );
      final saleLine = sale.items.single;
      expect(sale.total, 30);
      expect(saleLine.costingMethodAtSale, InventoryCostingMethod.batch);
      expect(
        saleLine.batchAllocations.map((allocation) => allocation.quantity),
        <double>[2, 1],
      );
      expect(
        saleLine.batchAllocations.map((allocation) => allocation.unitCost),
        <double>[3, 7],
      );
      expect(saleLine.lineCost, 13);
      expect(await _batchBalance(saleLine.batchAllocations.first.batchId), 0);
      expect(await _batchBalance(saleLine.batchAllocations.last.batchId), 3);

      final receivables =
          await AccountingService.resolveAccountRole('accounts_receivable');
      final revenue =
          await AccountingService.resolveAccountRole('sales_revenue');
      final cogs =
          await AccountingService.resolveAccountRole('cogs');
      final inventory =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      final saleLines = await _journalLines('sale', sale.id);
      expect(_amount(saleLines, receivables, 'debit'), 30);
      expect(_amount(saleLines, revenue, 'credit'), 30);
      expect(_amount(saleLines, cogs, 'debit'), 13);
      expect(_amount(saleLines, inventory, 'credit'), 13);

      final creditNote = await store.commerce.returnSale(
        sale.id,
        returnedQuantities: const <String, double>{
          'audit-cost-layer-product': 1,
        },
      );
      expect(creditNote.amount, 10);
      expect(creditNote.items.single.lineCost, 3);
      expect(
        creditNote.items.single.batchAllocations.single.batchId,
        saleLine.batchAllocations.first.batchId,
      );
      expect(await _batchBalance(saleLine.batchAllocations.first.batchId), 1);
      expect(await _batchBalance(saleLine.batchAllocations.last.batchId), 3);
      expect(
        await store.inventory.totalStockFromSqlite('audit-cost-layer-product'),
        4,
      );

      final returnLines = await _journalLines('sale_return', creditNote.id);
      expect(_amount(returnLines, receivables, 'credit'), 10);
      expect(_amount(returnLines, inventory, 'debit'), 3);
      expect(_amount(returnLines, cogs, 'credit'), 3);
      await store.accounting.refreshFromSqlite();
      expect(
        store.accounting.accountBalance(
          'customer',
          'audit-cost-layer-customer',
        ),
        20,
      );
    },
  );
}
