import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _seedSaleEditStore() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-edit-coffee',
    code: 'AUD-EDIT-COFFEE',
    stock: 0,
    price: 10,
    cost: 4,
  ));
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-edit-tea',
    code: 'AUD-EDIT-TEA',
    stock: 0,
    price: 20,
    cost: 6,
  ));
  await store.commerce.createPurchase(
    supplierId: 'audit-edit-supplier',
    supplierName: 'Audit edit supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: 'audit-edit-coffee',
        productName: 'Coffee',
        quantity: 5,
        unitCost: 4,
      ),
      PurchaseItem(
        productId: 'audit-edit-tea',
        productName: 'Tea',
        quantity: 3,
        unitCost: 6,
      ),
    ],
  );
  return store;
}

Future<Sale> _createTwoLineSale(AppStore store) => store.commerce.createSale(
      customerName: 'Audit edit customer',
      customerId: 'audit-edit-customer',
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <SaleItem>[
        SaleItem(
          productId: 'audit-edit-coffee',
          productName: 'Coffee',
          quantity: 2,
          unitPrice: 10,
        ),
        SaleItem(
          productId: 'audit-edit-tea',
          productName: 'Tea',
          quantity: 1,
          unitPrice: 20,
        ),
      ],
    );

Future<Map<String, List<Map<String, Object?>>>> _snapshot() async {
  final db = SqliteMigrationManager.database!;
  final result = <String, List<Map<String, Object?>>>{};
  for (final table in <String>[
    'sales',
    'sale_items',
    'stock_movements',
    'warehouse_inventory',
    'inventory_batch_balances',
    'journal_entries',
    'journal_lines',
    'account_transactions',
    'delivery_notes',
    'sync_queue',
  ]) {
    final rows = (await db.customSelect('SELECT * FROM $table').get())
        .map((row) => Map<String, Object?>.from(row.data))
        .toList();
    rows.sort((left, right) => jsonEncode(left).compareTo(jsonEncode(right)));
    result[table] = rows;
  }
  return result;
}

Future<List<Map<String, Object?>>> _postedJournalLines(String referenceId) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT jl.account_id, jl.debit, jl.credit
    FROM journal_lines jl
    INNER JOIN journal_entries je ON je.id = jl.entry_id
    WHERE je.reference_type = 'sale' AND je.reference_id = ?
      AND je.status = 'posted' AND je.deleted_at = ''
    ORDER BY jl.line_no
    ''',
    variables: <Variable<Object>>[Variable<String>(referenceId)],
  ).get();
  return rows.map((row) => Map<String, Object?>.from(row.data)).toList();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('posted sale edit removes a line and rebuilds stock, snapshot and journal',
      () async {
    final store = await _seedSaleEditStore();
    final sale = await _createTwoLineSale(store);
    expect(sale.total, 40);
    expect(await store.inventory.totalStockFromSqlite('audit-edit-coffee'), 3);
    expect(await store.inventory.totalStockFromSqlite('audit-edit-tea'), 2);

    final edited = await store.commerce.editPostedSale(
      saleId: sale.id,
      expectedVersion: sale.version,
      customerName: sale.customerName,
      customerId: sale.customerId,
      items: const <SaleItem>[
        SaleItem(
          productId: 'audit-edit-coffee',
          productName: 'Coffee',
          quantity: 1,
          unitPrice: 10,
        ),
      ],
    );

    expect(edited.id, sale.id);
    expect(edited.invoiceNo, sale.invoiceNo);
    expect(edited.version, sale.version + 1);
    expect(edited.total, 10);
    expect(edited.items, hasLength(1));
    expect(edited.items.single.productId, 'audit-edit-coffee');
    expect(edited.postedSnapshot, isNotNull);
    expect(edited.postedSnapshot!.lines, hasLength(1));
    expect(await store.inventory.totalStockFromSqlite('audit-edit-coffee'), 4);
    expect(await store.inventory.totalStockFromSqlite('audit-edit-tea'), 3);

    final lines = await _postedJournalLines(
      '${sale.id}:sale_edit:v${edited.version}',
    );
    final receivable =
        await AccountingService.resolveAccountRole('accounts_receivable');
    final revenue =
        await AccountingService.resolveAccountRole('sales_revenue');
    final cogs = await AccountingService.resolveAccountRole('cogs');
    final inventory =
        await AccountingService.resolveAccountRole('inventory_merchandise');
    double amount(String accountId, String side) => (lines
        .firstWhere((line) => line['account_id']?.toString() == accountId)[side]
        as num)
        .toDouble();

    expect(amount(receivable, 'debit'), 10);
    expect(amount(revenue, 'credit'), 10);
    expect(amount(cogs, 'debit'), 4);
    expect(amount(inventory, 'credit'), 4);
    await store.accounting.refreshFromSqlite();
    expect(
      store.accounting.accountBalance('customer', 'audit-edit-customer'),
      closeTo(10, 0.0001),
    );
  });

  test('posted sale edit rejects empty or missing-product lines without mutation',
      () async {
    final store = await _seedSaleEditStore();
    final sale = await _createTwoLineSale(store);
    final before = await _snapshot();

    await expectLater(
      store.commerce.editPostedSale(
        saleId: sale.id,
        expectedVersion: sale.version,
        customerName: sale.customerName,
        customerId: sale.customerId,
        items: const <SaleItem>[],
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.commerce.editPostedSale(
        saleId: sale.id,
        expectedVersion: sale.version,
        customerName: sale.customerName,
        customerId: sale.customerId,
        items: const <SaleItem>[
          SaleItem(
            productId: 'missing-audit-product',
            productName: 'Missing',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      ),
      throwsArgumentError,
    );

    expect(await _snapshot(), before);
  });

  test('posted sale edit rejects stale versions and linked delivery notes atomically',
      () async {
    final store = await _seedSaleEditStore();
    final sale = await _createTwoLineSale(store);
    final edited = await store.commerce.editPostedSale(
      saleId: sale.id,
      expectedVersion: sale.version,
      customerName: sale.customerName,
      customerId: sale.customerId,
      items: const <SaleItem>[
        SaleItem(
          productId: 'audit-edit-coffee',
          productName: 'Coffee',
          quantity: 2,
          unitPrice: 11,
        ),
        SaleItem(
          productId: 'audit-edit-tea',
          productName: 'Tea',
          quantity: 1,
          unitPrice: 20,
        ),
      ],
    );

    final beforeStaleAttempt = await _snapshot();
    await expectLater(
      store.commerce.editPostedSale(
        saleId: sale.id,
        expectedVersion: sale.version,
        customerName: sale.customerName,
        customerId: sale.customerId,
        items: const <SaleItem>[
          SaleItem(
            productId: 'audit-edit-coffee',
            productName: 'Coffee',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      ),
      throwsStateError,
    );
    expect(await _snapshot(), beforeStaleAttempt);

    await store.commerce.createDeliveryNoteFromSale(edited.id);
    final beforeLinkedAttempt = await _snapshot();
    await expectLater(
      store.commerce.editPostedSale(
        saleId: edited.id,
        expectedVersion: edited.version,
        customerName: edited.customerName,
        customerId: edited.customerId,
        items: const <SaleItem>[
          SaleItem(
            productId: 'audit-edit-coffee',
            productName: 'Coffee',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      ),
      throwsStateError,
    );
    expect(await _snapshot(), beforeLinkedAttempt);
  });
}
