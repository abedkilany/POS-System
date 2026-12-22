import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'w01-coffee';
const _customerId = 'w01-customer';

Future<AppStore> _openSalesFixture() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: _productId,
    code: 'W01-COFFEE',
    name: 'Coffee',
    stock: 0,
    price: 10,
    cost: 4,
  ));
  await store.commerce.createPurchase(
    supplierId: 'w01-supplier',
    supplierName: 'W01 supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: _productId,
        productName: 'Coffee',
        quantity: 10,
        unitCost: 4,
      ),
    ],
  );
  return store;
}

Future<Sale> _postCreditSale(AppStore store, {double discount = 0}) =>
    store.commerce.createSale(
      customerId: _customerId,
      customerName: 'W01 customer',
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      discount: discount,
      items: const <SaleItem>[
        SaleItem(
          productId: _productId,
          productName: 'Coffee',
          quantity: 3,
          unitPrice: 10,
        ),
      ],
    );

Future<List<Map<String, Object?>>> _saleJournal(String referenceType, String id) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT jl.account_id, jl.debit, jl.credit
    FROM journal_lines jl
    JOIN journal_entries je ON je.id = jl.entry_id
    WHERE je.reference_type = ? AND je.reference_id = ?
      AND je.status = 'posted' AND je.deleted_at = ''
    ORDER BY je.created_at, jl.line_no
    ''',
    variables: <Variable<Object>>[
      Variable<String>(referenceType),
      Variable<String>(id),
    ],
  ).get();
  return rows.map((row) => Map<String, Object?>.from(row.data)).toList();
}

Future<Map<String, List<Map<String, Object?>>>> _businessSnapshot() async {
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
    'sync_queue',
  ]) {
    final rows = await SqliteMigrationManager.database!
        .customSelect('SELECT * FROM $table ORDER BY rowid')
        .get();
    result[table] = rows
        .map((row) => Map<String, Object?>.from(row.data))
        .toList();
  }
  return result;
}

Widget _salesHost(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-W01-0001 posts exact receivable, revenue, cost, and stock deltas',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store, discount: 3);

    // Independent oracle: 3 units × $10 less the $3 invoice discount = $27;
    // 3 units × $4 purchase cost = $12; 10 received less 3 sold = 7.
    expect(sale.total, 27);
    expect(await store.inventory.totalStockFromSqlite(_productId), 7);
    final lines = await _saleJournal('sale', sale.id);
    expect(lines, hasLength(4));
    final debits = lines.fold<double>(
      0,
      (sum, row) => sum + (row['debit'] as num).toDouble(),
    );
    final credits = lines.fold<double>(
      0,
      (sum, row) => sum + (row['credit'] as num).toDouble(),
    );
    expect(debits, 39);
    expect(credits, 39);
    expect(lines.where((row) => (row['debit'] as num) > 0)
        .fold<double>(0, (sum, row) => sum + (row['debit'] as num).toDouble()), 39);
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', _customerId), 27);
  });

  test('AUD-T01C-W01-0002 rejects invalid sale payloads without persisting side effects',
      () async {
    final store = await _openSalesFixture();
    final before = await _businessSnapshot();
    for (final items in <List<SaleItem>>[
      const <SaleItem>[],
      const <SaleItem>[
        SaleItem(productId: _productId, productName: 'Coffee', quantity: 0, unitPrice: 10),
      ],
      const <SaleItem>[
        SaleItem(productId: _productId, productName: 'Coffee', quantity: -1, unitPrice: 10),
      ],
      const <SaleItem>[
        SaleItem(productId: 'w01-missing', productName: 'Missing', quantity: 1, unitPrice: 10),
      ],
    ]) {
      await expectLater(
        store.commerce.createSale(
          customerName: 'W01 customer',
          customerId: _customerId,
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: items,
        ),
        throwsArgumentError,
      );
    }
    expect(await _businessSnapshot(), before);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
  });

  test('AUD-T01C-W01-0003 posted sale edit applies only the explicit delta and rejects stale version',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final edited = await store.commerce.editPostedSale(
      saleId: sale.id,
      expectedVersion: sale.version,
      customerName: sale.customerName,
      customerId: sale.customerId,
      items: const <SaleItem>[
        SaleItem(productId: _productId, productName: 'Coffee', quantity: 2, unitPrice: 10),
      ],
    );
    // One fewer unit returns to stock; the remaining invoice is 2 × $10.
    expect(edited.id, sale.id);
    expect(edited.version, sale.version + 1);
    expect(edited.total, 20);
    expect(await store.inventory.totalStockFromSqlite(_productId), 8);
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', _customerId), 20);

    final beforeStaleRetry = await _businessSnapshot();
    await expectLater(
      store.commerce.editPostedSale(
        saleId: sale.id,
        expectedVersion: sale.version,
        customerName: sale.customerName,
        customerId: sale.customerId,
        items: const <SaleItem>[
          SaleItem(productId: _productId, productName: 'Coffee', quantity: 1, unitPrice: 10),
        ],
      ),
      throwsA(isA<StateError>()),
    );
    expect(await _businessSnapshot(), beforeStaleRetry);
  });

  test('AUD-T01C-W01-0004 partial return restores original cost and caps cumulative quantity',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final first = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    expect(first.items.single.quantity, 1);
    expect(first.items.single.batchAllocations.single.unitCost, 4);
    expect(await store.inventory.totalStockFromSqlite(_productId), 8);

    final beforeExcessReturn = await _businessSnapshot();
    await expectLater(
      store.commerce.returnSale(
        sale.id,
        returnedQuantities: const <String, double>{_productId: 3},
      ),
      throwsArgumentError,
    );
    expect(await _businessSnapshot(), beforeExcessReturn);

    final finalReturn = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 2},
    );
    expect(finalReturn.items.single.quantity, 2);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', _customerId), 0);
  });

  test('AUD-T01C-W01-0005 cancellation reverses posted sale effects once', () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    expect(await store.inventory.totalStockFromSqlite(_productId), 7);
    await store.commerce.cancelSale(sale.id);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', _customerId), 0);

    final reversal = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT COUNT(*) AS count
      FROM journal_entries
      WHERE reversed_entry_id IN (
        SELECT id FROM journal_entries
        WHERE reference_type = 'sale' AND reference_id = ?
      ) AND status = 'posted' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    expect(reversal.read<int>('count'), 1);
    await store.commerce.cancelSale(sale.id);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    final afterReplay = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT COUNT(*) AS count
      FROM journal_entries
      WHERE reversed_entry_id IN (
        SELECT id FROM journal_entries
        WHERE reference_type = 'sale' AND reference_id = ?
      ) AND status = 'posted' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    expect(afterReplay.read<int>('count'), 1);
  });

  test('AUD-T01C-W01-0006 cancelling a credit note restores the return delta once',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final creditNote = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    expect(await store.inventory.totalStockFromSqlite(_productId), 8);

    final cancelled = await store.commerce.cancelSaleReturn(
      creditNoteId: creditNote.id,
      expectedVersion: creditNote.version,
    );
    expect(cancelled.status.toLowerCase(), 'cancelled');
    expect(await store.inventory.totalStockFromSqlite(_productId), 7);
    await expectLater(
      store.commerce.cancelSaleReturn(
        creditNoteId: creditNote.id,
        expectedVersion: cancelled.version,
      ),
      throwsA(isA<StateError>()),
    );
    expect(await store.inventory.totalStockFromSqlite(_productId), 7);
  });

  test('AUD-T01C-W01-0007 invoice settlement persists allocation and rejects overpayment',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final before = await _businessSnapshot();
    await expectLater(
      store.commerce.settleSalePayment(
        saleId: sale.id,
        amount: 31,
        idempotencyKey: 'w01-overpay',
      ),
      throwsStateError,
    );
    expect(await _businessSnapshot(), before);

    final settled = await store.commerce.settleSalePayment(
      saleId: sale.id,
      amount: 10,
      idempotencyKey: 'w01-receipt-1',
    );
    // A $30 invoice less a $10 receipt leaves $20 open; the receipt itself
    // must be allocated to this invoice in durable SQLite rows.
    expect(settled.balanceDue, 20);
    final receipt = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT p.amount, a.reference_id, a.amount AS allocated_amount
      FROM payment_vouchers p
      JOIN payment_allocations a ON a.voucher_id = p.id
      WHERE p.idempotency_key = ?
      ''',
      variables: <Variable<Object>>[Variable<String>('w01-receipt-1')],
    ).getSingle();
    expect((receipt.data['amount'] as num).toDouble(), 10);
    expect(receipt.data['reference_id'], sale.id);
    expect((receipt.data['allocated_amount'] as num).toDouble(), 10);
  });

  testWidgets('AUD-T01C-W01-0008 held cart survives page restart and restores its item',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('W01-COFFEE'), findsOneWidget);
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 lunch order');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.textContaining('items: 0'), findsOneWidget);
    expect(find.textContaining('Restore (1)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('Restore (1)'), findsOneWidget);

    await tester.tap(find.textContaining('Restore (1)'));
    await tester.pumpAndSettle();
    expect(find.text('W01 lunch order'), findsOneWidget);
    await tester.tap(find.text('W01 lunch order'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('W01-COFFEE'), findsOneWidget);
    expect(find.textContaining('10.00'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0009 deleting a held cart removes its persisted entry',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 discard order');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.textContaining('Restore (1)'));
    await tester.pumpAndSettle();
    expect(find.text('W01 discard order'), findsOneWidget);
    await tester.tap(find.byTooltip(tr.text('delete')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('W01 discard order'), findsNothing);
    expect(find.textContaining('Restore (1)'), findsNothing);
    await tester.tap(find.text(tr.text('close')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0010 quick grid selection persists across page remount',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));

    await tester.tap(find.widgetWithText(TextButton, tr.text('edit_layout')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Coffee').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField).last, 'W01 Quick');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('W01 Quick'), findsOneWidget);
    await tester.tap(find.text('W01 Quick'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('W01-COFFEE'), findsOneWidget);
    expect(find.textContaining('10.00'), findsWidgets);
    await tester.tap(find.byTooltip(tr.text('increase_qty')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.widget<TextFormField>(find.byType(TextFormField).first).initialValue,
        '2');
    expect(find.textContaining('20.00'), findsWidgets);
    await tester.tap(find.byTooltip(tr.text('delete')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(TextFormField), findsNothing);
    expect(find.textContaining('items: 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
