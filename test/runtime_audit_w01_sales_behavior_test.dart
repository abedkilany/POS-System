import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/invoice_pdf_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;
import 'app_store_workflow_test.dart' as cashSupport;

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

Future<AppStore> _reopenPersistedSalesStore() async {
  await support.shutdownPhase5SqliteStoreForTesting();
  final status = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  if (!status.sqliteFoundationReady || SqliteMigrationManager.database == null) {
    throw StateError('The persisted SQLite fixture did not reopen.');
  }
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
  final store = AppStore();
  await store.runtime.initialize();
  return store;
}

Future<void> _closeReopenedSalesStore(AppStore store) async {
  await store.runtime.prepareForShutdown();
  store.dispose();
  await LocalDatabaseService.flushPendingWrites();
  await LocalDatabaseService.resetForTesting();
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
    'payment_vouchers',
    'payment_allocations',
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
    final originalReversal = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT COUNT(*) AS n FROM journal_entries
      WHERE reversed_entry_id IN (
        SELECT id FROM journal_entries
        WHERE reference_type = 'sale' AND reference_id = ?
      ) AND status = 'posted' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    expect(originalReversal.read<int>('n'), 1);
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
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', _customerId), 30);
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

    // An active draft cannot be overwritten by a held draft.
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    await tester.tap(find.textContaining('Restore (1)'));
    await tester.pumpAndSettle();
    expect(find.text('W01 lunch order'), findsOneWidget);
    await tester.tap(find.text('W01 lunch order'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('Restore (1)'), findsOneWidget);
    expect(tester.widget<TextFormField>(find.byType(TextFormField).first).initialValue,
        '1');
    await tester.tap(find.text(tr.text('close')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('delete')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    await tester.tap(find.textContaining('Restore (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('W01 lunch order'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('W01-COFFEE'), findsOneWidget);
    expect(find.textContaining('10.00'), findsWidgets);
    expect(find.textContaining('Restore (1)'), findsNothing);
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

  testWidgets('AUD-T01C-W01-0010 quick tile adds, changes quantity, and removes cart line',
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
    await tester.tap(find.widgetWithText(TextButton, tr.text('edit_layout')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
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
    await tester.enterText(find.byType(TextFormField).first, '0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.widget<TextFormField>(find.byType(TextFormField).first).initialValue,
        '1');
    expect(find.textContaining('10.00'), findsWidgets);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    await tester.tap(find.byTooltip(tr.text('delete')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(TextFormField), findsNothing);
    expect(find.textContaining('items: 0'), findsOneWidget);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    expect(tester.takeException(), isNull);
  });

  test('AUD-T01C-W01-0011 restricted role cannot mutate a posted sale or return',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final note = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w01-read-only',
        fullName: 'W01 read only',
        username: 'w01-read-only',
        passwordHash: '',
        roleId: 'w01-no-permissions',
      ),
      currentRole: 'w01-no-permissions',
      permissions: <String>{},
      rememberLogin: false,
    );
    final beforeDeniedActions = await _businessSnapshot();

    await expectLater(store.commerce.cancelSale(sale.id), throwsStateError);
    await expectLater(
      store.commerce.returnSale(
        sale.id,
        returnedQuantities: const <String, double>{_productId: 1},
      ),
      throwsStateError,
    );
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
      throwsStateError,
    );
    await expectLater(
      store.commerce.cancelSaleReturn(
        creditNoteId: note.id,
        expectedVersion: note.version,
      ),
      throwsStateError,
    );
    await expectLater(
      store.commerce.editSaleReturn(
        creditNoteId: note.id,
        expectedVersion: note.version,
        returnedQuantities: const <String, double>{_productId: 2},
      ),
      throwsStateError,
    );
    await expectLater(
      store.commerce.settleSalePayment(
        saleId: sale.id,
        amount: 1,
        idempotencyKey: 'w01-denied-receipt',
      ),
      throwsStateError,
    );
    await expectLater(
      store.commerce.refundSaleCash(
        saleId: sale.id,
        amount: 1,
        idempotencyKey: 'w01-denied-refund',
      ),
      throwsStateError,
    );

    expect(await _businessSnapshot(), beforeDeniedActions);
  });

  test('AUD-T01C-W01-0012 simultaneous sales preserve total stock and balanced journals',
      () async {
    final store = await _openSalesFixture();
    Future<Sale> competingSale(String customer) => store.commerce.createSale(
          customerName: customer,
          customerId: 'w01-concurrent-customer',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <SaleItem>[
            SaleItem(
              productId: _productId,
              productName: 'Coffee',
              quantity: 4,
              unitPrice: 10,
            ),
          ],
        );

    final sales = await Future.wait(<Future<Sale>>[
      competingSale('W01 lane A'),
      competingSale('W01 lane B'),
    ]);
    // Two concurrent four-unit sales consume eight of ten received units.
    expect(sales.map((sale) => sale.total).toList(), <double>[40, 40]);
    expect(await store.inventory.totalStockFromSqlite(_productId), 2);
    final rows = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT je.reference_id, SUM(jl.debit) AS debits, SUM(jl.credit) AS credits
      FROM journal_entries je
      JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.reference_type = 'sale' AND je.status = 'posted' AND je.deleted_at = ''
      GROUP BY je.reference_id
      ''',
    ).get();
    expect(rows, hasLength(2));
    for (final row in rows) {
      expect((row.data['debits'] as num).toDouble(), 56);
      expect((row.data['credits'] as num).toDouble(), 56);
    }
  });

  test('AUD-T01C-W01-0013 concurrent posted-sale edits accept one version',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    Future<bool> editTo(double quantity) async {
      try {
        await store.commerce.editPostedSale(
          saleId: sale.id,
          expectedVersion: sale.version,
          customerName: sale.customerName,
          customerId: sale.customerId,
          items: <SaleItem>[
            SaleItem(
              productId: _productId,
              productName: 'Coffee',
              quantity: quantity,
              unitPrice: 10,
            ),
          ],
        );
        return true;
      } catch (_) {
        return false;
      }
    }

    final winners = await Future.wait(<Future<bool>>[editTo(2), editTo(1)]);
    expect(winners.where((winner) => winner).length, 1);
    final persisted = store.commerce.sales.singleWhere((item) => item.id == sale.id);
    expect(persisted.version, sale.version + 1);
    expect(persisted.total, anyOf(10, 20));
    expect(await store.inventory.totalStockFromSqlite(_productId),
        persisted.items.single.quantity == 1 ? 9 : 8);
  });

  test('AUD-T01C-W01-0014 concurrent identical returns never exceed sold units',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    Future<bool> returnTwo() async {
      try {
        await store.commerce.returnSale(
          sale.id,
          returnedQuantities: const <String, double>{_productId: 2},
        );
        return true;
      } catch (_) {
        return false;
      }
    }

    final outcomes = await Future.wait(<Future<bool>>[returnTwo(), returnTwo()]);
    expect(outcomes.where((accepted) => accepted).length, 1);
    expect(await store.inventory.totalStockFromSqlite(_productId), 8);
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', _customerId), 10);
  });

  test('AUD-T01C-W01-0015 concurrent receipt retries with one key persist once',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    Future<void> receive() => store.commerce.settleSalePayment(
          saleId: sale.id,
          amount: 10,
          idempotencyKey: 'w01-concurrent-receipt',
        );
    await Future.wait(<Future<void>>[receive(), receive()]);

    final db = SqliteMigrationManager.database!;
    final vouchers = await db.customSelect(
      "SELECT COUNT(*) AS n FROM payment_vouchers WHERE idempotency_key = 'w01-concurrent-receipt' AND deleted_at = ''",
    ).getSingle();
    final allocations = await db.customSelect(
      "SELECT COUNT(*) AS n FROM payment_allocations WHERE reference_type = 'sale' AND reference_id = ? AND status = 'active' AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    expect(vouchers.read<int>('n'), 1);
    expect(allocations.read<int>('n'), 1);
    final persisted = store.commerce.sales.singleWhere((item) => item.id == sale.id);
    expect(persisted.balanceDue, 20);
  });

  test('AUD-T01C-W01-0016 concurrent sale cancellation restores stock once',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    Future<void> cancel() async {
      try {
        await store.commerce.cancelSale(sale.id);
      } catch (_) {
        // A concurrent loser may observe the already-cancelled version.
      }
    }
    await Future.wait(<Future<void>>[cancel(), cancel()]);

    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    final reversals = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT COUNT(*) AS n FROM journal_entries
      WHERE reversed_entry_id IN (
        SELECT id FROM journal_entries WHERE reference_type = 'sale' AND reference_id = ?
      ) AND status = 'posted' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    expect(reversals.read<int>('n'), 1);
  });

  test('AUD-T01C-W01-0017 concurrent return cancellations apply one reversal',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final note = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    Future<void> cancel() async {
      try {
        await store.commerce.cancelSaleReturn(
          creditNoteId: note.id,
          expectedVersion: note.version,
        );
      } catch (_) {
        // A concurrent loser may observe the already-cancelled version.
      }
    }
    await Future.wait(<Future<void>>[cancel(), cancel()]);

    expect(await store.inventory.totalStockFromSqlite(_productId), 7);
    final reversals = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT COUNT(*) AS n FROM journal_entries
      WHERE reversed_entry_id IN (
        SELECT id FROM journal_entries
        WHERE reference_type = 'sale_return' AND reference_id = ?
      ) AND status = 'posted' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(note.id)],
    ).getSingle();
    expect(reversals.read<int>('n'), 1);
  });

  test('AUD-T01C-W01-0018 failed sale reversal rolls stock and journal back',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final db = SqliteMigrationManager.database!;
    final before = await _businessSnapshot();
    await db.customStatement('''
      CREATE TEMP TRIGGER w01_fail_sale_cancel
      BEFORE UPDATE ON journal_entries
      WHEN NEW.reference_type = 'sale' AND NEW.reference_id = '${sale.id}'
        AND NEW.status = 'reversed'
      BEGIN SELECT RAISE(ABORT, 'injected sale reversal failure'); END
    ''');
    try {
      await expectLater(store.commerce.cancelSale(sale.id), throwsA(anything));
      expect(await _businessSnapshot(), before);
      expect(await store.inventory.totalStockFromSqlite(_productId), 7);
    } finally {
      await db.customStatement('DROP TRIGGER w01_fail_sale_cancel');
    }
    await store.commerce.cancelSale(sale.id);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
  });

  test('AUD-T02-W01 sale cancellation outbox abort rolls back business and retries once',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final db = SqliteMigrationManager.database!;
    final before = await _businessSnapshot();
    await db.customStatement('''
      CREATE TEMP TRIGGER w01_fail_sale_cancel_event
      BEFORE INSERT ON sync_events
      WHEN NEW.entity_type = 'sale' AND NEW.entity_id = '${sale.id}'
        AND NEW.operation = 'sale_cancel'
      BEGIN SELECT RAISE(ABORT, 'injected sale cancellation event failure'); END
    ''');
    try {
      await expectLater(store.commerce.cancelSale(sale.id), throwsA(anything));
      expect(await _businessSnapshot(), before);
      expect(await store.inventory.totalStockFromSqlite(_productId), 7);
    } finally {
      await db.customStatement('DROP TRIGGER w01_fail_sale_cancel_event');
    }
    await store.commerce.cancelSale(sale.id);
    final events = await db.customSelect(
      "SELECT operation FROM sync_events WHERE entity_type = 'sale' AND entity_id = ? AND operation = 'sale_cancel'",
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).get();
    expect(events, hasLength(1));
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
  });

  test('AUD-T02-W01 sale return outbox abort rolls back stock, credit note, journal and retries',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final db = SqliteMigrationManager.database!;
    final before = await _businessSnapshot();
    await db.customStatement('''
      CREATE TEMP TRIGGER w01_fail_sale_return_event
      BEFORE INSERT ON sync_events
      WHEN NEW.entity_type = 'sale' AND NEW.entity_id = '${sale.id}'
        AND NEW.operation = 'return'
      BEGIN SELECT RAISE(ABORT, 'injected sale return event failure'); END
    ''');
    try {
      await expectLater(
        store.commerce.returnSale(
          sale.id,
          returnedQuantities: const <String, double>{_productId: 1},
        ),
        throwsA(anything),
      );
      expect(await _businessSnapshot(), before);
      expect(await store.inventory.totalStockFromSqlite(_productId), 7);
    } finally {
      await db.customStatement('DROP TRIGGER w01_fail_sale_return_event');
    }
    final note = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    expect(note.originalSaleId, sale.id);
    expect(await store.inventory.totalStockFromSqlite(_productId), 8);
    final events = await db.customSelect(
      "SELECT operation FROM sync_events WHERE entity_type = 'sale' AND entity_id = ? AND operation = 'return'",
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).get();
    expect(events, hasLength(1));
  });

  test('AUD-T01C-W01-0019 failed credit-note reversal leaves returned stock intact',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final note = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    final db = SqliteMigrationManager.database!;
    final before = await _businessSnapshot();
    await db.customStatement('''
      CREATE TEMP TRIGGER w01_fail_return_cancel
      BEFORE UPDATE ON journal_entries
      WHEN NEW.reference_type = 'sale_return' AND NEW.reference_id = '${note.id}'
        AND NEW.status = 'reversed'
      BEGIN SELECT RAISE(ABORT, 'injected return reversal failure'); END
    ''');
    try {
      await expectLater(
        store.commerce.cancelSaleReturn(
          creditNoteId: note.id,
          expectedVersion: note.version,
        ),
        throwsA(anything),
      );
      expect(await _businessSnapshot(), before);
      expect(await store.inventory.totalStockFromSqlite(_productId), 8);
    } finally {
      await db.customStatement('DROP TRIGGER w01_fail_return_cancel');
    }
    final cancelled = await store.commerce.cancelSaleReturn(
      creditNoteId: note.id,
      expectedVersion: note.version,
    );
    expect(cancelled.status.toLowerCase(), 'cancelled');
    expect(await store.inventory.totalStockFromSqlite(_productId), 7);
  });

  test('AUD-T01C-W01-0020 failed receipt allocation rolls the settlement back',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final db = SqliteMigrationManager.database!;
    const key = 'w01-fail-receipt-then-retry';
    final before = await _businessSnapshot();
    await db.customStatement('''
      CREATE TEMP TRIGGER w01_fail_receipt_allocation
      BEFORE INSERT ON payment_allocations
      WHEN NEW.reference_type = 'sale' AND NEW.reference_id = '${sale.id}'
      BEGIN SELECT RAISE(ABORT, 'injected receipt allocation failure'); END
    ''');
    try {
      await expectLater(
        store.commerce.settleSalePayment(
          saleId: sale.id,
          amount: 10,
          idempotencyKey: key,
        ),
        throwsA(anything),
      );
      expect(await _businessSnapshot(), before);
      expect(store.commerce.sales.singleWhere((item) => item.id == sale.id).balanceDue,
          30);
    } finally {
      await db.customStatement('DROP TRIGGER w01_fail_receipt_allocation');
    }
    final settled = await store.commerce.settleSalePayment(
      saleId: sale.id,
      amount: 10,
      idempotencyKey: key,
    );
    expect(settled.balanceDue, 20);
  });

  testWidgets('AUD-T01C-W01-0021 hold, restore, and clear cart honor empty and restricted boundaries',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    var tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    expect(find.widgetWithText(TextButton, tr.text('clear_cart')), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text(tr.text('hold_cart')), findsNothing);
    expect(find.textContaining('Restore ('), findsNothing);

    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('clear_cart')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.text('clear')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('items: 0'), findsOneWidget);
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 restricted cart');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w01-no-sell',
        fullName: 'W01 no sell',
        username: 'w01-no-sell',
        passwordHash: '',
        roleId: 'w01-no-sell-role',
      ),
      currentRole: 'w01-no-sell-role',
      permissions: <String>{},
      rememberLogin: false,
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    final clearButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, tr.text('clear_cart')),
    );
    expect(clearButton.onPressed, isNull);
    expect(
      tester.widget<TextButton>(find.widgetWithText(TextButton, tr.text('hold')))
          .onPressed,
      isNull,
    );
    final restoreButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Restore (1)'),
    );
    expect(restoreButton.onPressed, isNull);
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.widget<TextFormField>(find.byType(TextFormField).first).initialValue,
        '1');
    expect(find.textContaining('W01-COFFEE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('AUD-T01C-W01-0022 editing a sale return rebuilds quantity and ledger delta',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final note = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    final edited = await store.commerce.editSaleReturn(
      creditNoteId: note.id,
      expectedVersion: note.version,
      returnedQuantities: const <String, double>{_productId: 2},
    );
    // Two units returned from a three-unit, $10 sale leave one unit and $10 due.
    expect(edited.items.single.quantity, 2);
    expect(edited.version, note.version + 1);
    expect(await store.inventory.totalStockFromSqlite(_productId), 9);
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', _customerId), 10);

    final beforeInvalid = await _businessSnapshot();
    await expectLater(
      store.commerce.editSaleReturn(
        creditNoteId: note.id,
        expectedVersion: edited.version,
        returnedQuantities: const <String, double>{_productId: 4},
      ),
      throwsArgumentError,
    );
    expect(await _businessSnapshot(), beforeInvalid);
    await expectLater(
      store.commerce.editSaleReturn(
        creditNoteId: note.id,
        expectedVersion: note.version,
        returnedQuantities: const <String, double>{_productId: 1},
      ),
      throwsStateError,
    );
    expect(await _businessSnapshot(), beforeInvalid);
  });

  test('AUD-T01C-W01-0023 concurrent sale-return edits accept one note version',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final note = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    Future<bool> editTo(double quantity) async {
      try {
        await store.commerce.editSaleReturn(
          creditNoteId: note.id,
          expectedVersion: note.version,
          returnedQuantities: <String, double>{_productId: quantity},
        );
        return true;
      } catch (_) {
        return false;
      }
    }

    final outcomes = await Future.wait(<Future<bool>>[editTo(2), editTo(3)]);
    expect(outcomes.where((accepted) => accepted).length, 1);
    expect(await store.inventory.totalStockFromSqlite(_productId),
        store.commerce.creditNotes.singleWhere((item) => item.id == note.id)
                    .items.single.quantity ==
                2
            ? 9
            : 10);
    expect(
      store.commerce.creditNotes.singleWhere((item) => item.id == note.id).version,
      note.version + 1,
    );
  });

  test('AUD-T01C-W01-0024 failed sale-return edit rolls back before retry',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final note = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    final db = SqliteMigrationManager.database!;
    final before = await _businessSnapshot();
    await db.customStatement('''
      CREATE TEMP TRIGGER w01_fail_sale_return_edit
      BEFORE INSERT ON journal_entries
      WHEN NEW.reference_type = 'sale_return'
        AND NEW.reference_id LIKE '%:sale_return_edit:%'
      BEGIN SELECT RAISE(ABORT, 'injected sale-return edit failure'); END
    ''');
    try {
      await expectLater(
        store.commerce.editSaleReturn(
          creditNoteId: note.id,
          expectedVersion: note.version,
          returnedQuantities: const <String, double>{_productId: 2},
        ),
        throwsA(anything),
      );
      expect(await _businessSnapshot(), before);
      expect(await store.inventory.totalStockFromSqlite(_productId), 8);
    } finally {
      await db.customStatement('DROP TRIGGER w01_fail_sale_return_edit');
    }
    final edited = await store.commerce.editSaleReturn(
      creditNoteId: note.id,
      expectedVersion: note.version,
      returnedQuantities: const <String, double>{_productId: 2},
    );
    expect(edited.items.single.quantity, 2);
    expect(await store.inventory.totalStockFromSqlite(_productId), 9);
  });

  testWidgets('AUD-T01C-W01-0025 invoice history displays persisted records while print remains denied',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final note = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w01-invoice-reader',
        fullName: 'W01 invoice reader',
        username: 'w01-invoice-reader',
        passwordHash: '',
        roleId: 'w01-invoice-reader-role',
      ),
      currentRole: 'w01-invoice-reader-role',
      permissions: <String>{},
      rememberLogin: false,
    );
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.widgetWithText(OutlinedButton, tr.text('recent_invoices')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text(sale.invoiceNo), findsOneWidget);
    expect(find.text(note.creditNoteNo), findsOneWidget);

    await tester.tap(find.text(note.creditNoteNo));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Coffee'), findsOneWidget);
    expect(find.textContaining('10.00'), findsWidgets);
    expect(find.widgetWithText(OutlinedButton, tr.text('print_invoice')), findsNothing);
    await tester.tap(find.text(note.creditNoteNo));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    await tester.tap(find.text(sale.invoiceNo));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final deniedPrint = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, tr.text('print_invoice')),
    );
    expect(deniedPrint.onPressed, isNull);
    final deniedShare = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, tr.text('share_pdf')),
    );
    expect(deniedShare.onPressed, isNull);
    expect(find.text('Coffee'), findsOneWidget);
    expect(find.textContaining('30.00'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0026 held-cart restore is disabled for a restricted seller',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 protected');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w01-restore-denied',
        fullName: 'W01 restore denied',
        username: 'w01-restore-denied',
        passwordHash: '',
        roleId: 'w01-restore-denied-role',
      ),
      currentRole: 'w01-restore-denied-role',
      permissions: <String>{},
      rememberLogin: false,
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final restore = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Restore (1)'),
    );
    expect(restore.onPressed, isNull);
    expect(find.text('W01 protected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('AUD-T01C-W01-0027 restricted seller cannot issue sale cash refund',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w01-refund-denied',
        fullName: 'W01 refund denied',
        username: 'w01-refund-denied',
        passwordHash: '',
        roleId: 'w01-refund-denied-role',
      ),
      currentRole: 'w01-refund-denied-role',
      permissions: <String>{},
      rememberLogin: false,
    );
    final beforeDeniedRefund = await _businessSnapshot();
    await expectLater(
      store.commerce.refundSaleCash(
        saleId: sale.id,
        amount: 1,
        idempotencyKey: 'w01-restricted-refund',
      ),
      throwsStateError,
    );
    expect(await _businessSnapshot(), beforeDeniedRefund);
  });

  test('AUD-T01C-W01-0028 sale return and receipt survive SQLite process restart',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    await store.commerce.settleSalePayment(
      saleId: sale.id,
      amount: 5,
      idempotencyKey: 'w01-restart-receipt',
    );

    final reopened = await _reopenPersistedSalesStore();
    addTearDown(() => _closeReopenedSalesStore(reopened));
    final restoredSale = reopened.commerce.sales.singleWhere((item) => item.id == sale.id);
    expect(restoredSale.total, 30);
    expect(restoredSale.returnedAmount, 10);
    expect(restoredSale.balanceDue, 15);
    expect(await reopened.inventory.totalStockFromSqlite(_productId), 8);
    await reopened.accounting.refreshFromSqlite();
    expect(reopened.accounting.accountBalance('customer', _customerId), 15);
    final receipt = await SqliteMigrationManager.database!.customSelect(
      "SELECT amount FROM payment_vouchers WHERE idempotency_key = 'w01-restart-receipt' AND deleted_at = ''",
    ).getSingle();
    expect((receipt.data['amount'] as num).toDouble(), 5);
  });

  test('AUD-T01C-W01-0029 sale and return cancellations survive SQLite restart',
      () async {
    final store = await _openSalesFixture();
    final cancelledSale = await _postCreditSale(store);
    await store.commerce.cancelSale(cancelledSale.id);
    final saleWithReturn = await _postCreditSale(store);
    final note = await store.commerce.returnSale(
      saleWithReturn.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    await store.commerce.cancelSaleReturn(
      creditNoteId: note.id,
      expectedVersion: note.version,
    );

    final reopened = await _reopenPersistedSalesStore();
    addTearDown(() => _closeReopenedSalesStore(reopened));
    expect(
      reopened.commerce.sales.singleWhere((item) => item.id == cancelledSale.id).isCancelled,
      isTrue,
    );
    expect(
      reopened.commerce.creditNotes.singleWhere((item) => item.id == note.id).status.toLowerCase(),
      'cancelled',
    );
    expect(await reopened.inventory.totalStockFromSqlite(_productId), 7);
  });

  test('AUD-T01C-W01-0030 posted sale and return edits survive SQLite restart',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final editedSale = await store.commerce.editPostedSale(
      saleId: sale.id,
      expectedVersion: sale.version,
      customerName: sale.customerName,
      customerId: sale.customerId,
      items: const <SaleItem>[
        SaleItem(productId: _productId, productName: 'Coffee', quantity: 2, unitPrice: 10),
      ],
    );
    final note = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    final editedNote = await store.commerce.editSaleReturn(
      creditNoteId: note.id,
      expectedVersion: note.version,
      returnedQuantities: const <String, double>{_productId: 2},
    );

    final reopened = await _reopenPersistedSalesStore();
    addTearDown(() => _closeReopenedSalesStore(reopened));
    final savedSale = reopened.commerce.sales.singleWhere((item) => item.id == sale.id);
    final savedNote = reopened.commerce.creditNotes.singleWhere((item) => item.id == note.id);
    expect(savedSale.version, editedSale.version);
    expect(savedSale.total, 20);
    expect(savedNote.version, editedNote.version);
    expect(savedNote.items.single.quantity, 2);
    expect(await reopened.inventory.totalStockFromSqlite(_productId), 10);
  });

  testWidgets('AUD-T01C-W01-0031 held cart and quick grid survive SQLite restart',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    var tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));

    await tester.tap(find.widgetWithText(TextButton, tr.text('edit_layout')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Coffee').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField).last, 'W01 Durable');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('W01 Durable'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 durable held');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('W01 Durable'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 delete after restart');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final reopened = await _reopenPersistedSalesStore();
    await tester.pumpWidget(_salesHost(reopened));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    expect(find.text('W01 Durable'), findsOneWidget);
    expect(find.text('W01 durable held'), findsOneWidget);
    expect(find.text('W01 delete after restart'), findsOneWidget);
    expect(find.textContaining('Restore (2)'), findsOneWidget);
    await tester.tap(find.textContaining('Restore (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('close')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('W01 Durable'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('W01-COFFEE'), findsOneWidget);
    await tester.tap(find.textContaining('Restore (2)'));
    await tester.pumpAndSettle();
    final deleteRow = find.ancestor(
      of: find.text('W01 delete after restart'),
      matching: find.byType(ListTile),
    ).first;
    await tester.tap(
      find.descendant(of: deleteRow, matching: find.byTooltip(tr.text('delete'))),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('W01 delete after restart'), findsNothing);
    await tester.tap(find.text(tr.text('close')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('W01-COFFEE'), findsOneWidget);
    expect(find.textContaining('Restore (1)'), findsOneWidget);
    await tester.tap(find.byTooltip(tr.text('delete')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('items: 0'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _closeReopenedSalesStore(reopened);
    final afterDeleteRestart = await _reopenPersistedSalesStore();
    addTearDown(() => _closeReopenedSalesStore(afterDeleteRestart));
    await tester.pumpWidget(_salesHost(afterDeleteRestart));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    expect(find.text('W01 delete after restart'), findsNothing);
    expect(find.textContaining('Restore (1)'), findsOneWidget);
    await tester.tap(find.textContaining('Restore (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('W01 durable held'));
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
    expect(find.textContaining('items: 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('AUD-T01C-W01-0032 sale refund ledger and sync state survive restart',
      () async {
    final store = await _openSalesFixture();
    await cashSupport.seedOpenCashDrawerForStore(store);
    final sale = await _postCreditSale(store);
    await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    final refunded = await store.commerce.refundSaleCash(
      saleId: sale.id,
      amount: 10,
      idempotencyKey: 'w01-cash-refund',
    );
    expect(refunded, 10);
    final beforeRestart = await SqliteMigrationManager.database!.customSelect(
      "SELECT amount, sync_status FROM cash_ledger_transactions WHERE idempotency_key = 'sale_refund:${sale.id}:w01-cash-refund' AND deleted_at = ''",
    ).getSingle();
    expect((beforeRestart.data['amount'] as num).toDouble(), 10);
    expect(beforeRestart.data['sync_status'], 'pending');

    final reopened = await _reopenPersistedSalesStore();
    addTearDown(() => _closeReopenedSalesStore(reopened));
    final afterRestart = await SqliteMigrationManager.database!.customSelect(
      "SELECT amount, sync_status FROM cash_ledger_transactions WHERE idempotency_key = 'sale_refund:${sale.id}:w01-cash-refund' AND deleted_at = ''",
    ).getSingle();
    expect((afterRestart.data['amount'] as num).toDouble(), 10);
    expect(afterRestart.data['sync_status'], 'pending');
    expect(await reopened.inventory.totalStockFromSqlite(_productId), 8);
  });

  test('AUD-T01C-W01-0033 invoice sharing sends the built PDF and changes no sale data',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final before = await _businessSnapshot();
    final sharedFiles = <Map<String, Object?>>[];
    const channel = MethodChannel('net.nfet.printing');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'sharePdf') return null;
      final arguments = Map<String, Object?>.from(call.arguments as Map);
      sharedFiles.add(arguments);
      return 1;
    });
    try {
      await Future.wait(<Future<void>>[
        InvoicePdfService.shareInvoice(
          sale: sale,
          profile: store.runtime.profile,
          locale: const Locale('en'),
        ),
        InvoicePdfService.shareInvoice(
          sale: sale,
          profile: store.runtime.profile,
          locale: const Locale('en'),
        ),
      ]);
    } finally {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
    expect(sharedFiles, hasLength(2));
    for (final file in sharedFiles) {
      expect(file['name'], '${sale.invoiceNo}.pdf');
      final bytes = file['doc'] as List<int>;
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    }
    expect(await _businessSnapshot(), before);
  });

  testWidgets('AUD-T01C-W01-0034 empty invoice history has no stale detail action',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.widgetWithText(OutlinedButton, tr.text('recent_invoices')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text(tr.text('no_sales')), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, tr.text('print_invoice')), findsNothing);
    expect(find.widgetWithText(OutlinedButton, tr.text('share_pdf')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0035 malformed quick-grid storage falls back without changing inventory',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await LocalDatabaseService.setString('sale_quick_product_pages_v1', '{malformed');
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    expect(find.text(tr.text('quick_product_grid')), findsOneWidget);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    expect(tester.takeException(), isNull);
  });

  test('AUD-T01C-W01-0036 sale lifecycle mutations remain in the direct-sync outbox',
      () async {
    final store = await _openSalesFixture();
    await store.runtime.recoverExistingStoreIdentity(
      storeId: 'ST-W01-SYNC',
      deviceRole: DeviceRole.host,
      syncMode: SyncMode.directConnected,
    );

    final cancelledSale = await _postCreditSale(store);
    await store.commerce.cancelSale(cancelledSale.id);
    final returnedSale = await _postCreditSale(store);
    final note = await store.commerce.returnSale(
      returnedSale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    await store.commerce.cancelSaleReturn(
      creditNoteId: note.id,
      expectedVersion: note.version,
    );
    final editedReturnSale = await _postCreditSale(store);
    final editableNote = await store.commerce.returnSale(
      editedReturnSale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    await store.commerce.editSaleReturn(
      creditNoteId: editableNote.id,
      expectedVersion: editableNote.version,
      returnedQuantities: const <String, double>{_productId: 2},
    );
    final settledSale = await _postCreditSale(store);
    await store.commerce.settleSalePayment(
      saleId: settledSale.id,
      amount: 5,
      idempotencyKey: 'w01-sync-receipt',
    );

    Future<List<Map<String, Object?>>> operations(String saleId) async {
      final rows = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT event.operation, event.is_synced, queue.status AS queue_status
        FROM sync_events event
        JOIN sync_queue queue ON queue.change_id = event.id
        WHERE event.entity_type = 'sale' AND event.entity_id = ?
          AND queue.target = 'host'
        ORDER BY event.sequence
        ''',
        variables: <Variable<Object>>[Variable<String>(saleId)],
      ).get();
      return rows.map((row) => Map<String, Object?>.from(row.data)).toList();
    }

    final cancellationOps = await operations(cancelledSale.id);
    expect(cancellationOps.map((row) => row['operation']), containsAll(<String>['create', 'sale_cancel']));
    final returnOps = await operations(returnedSale.id);
    expect(returnOps.map((row) => row['operation']), containsAll(<String>['create', 'return', 'cancel_return']));
    final editOps = await operations(editedReturnSale.id);
    expect(editOps.map((row) => row['operation']), containsAll(<String>['create', 'return', 'edit_return']));
    final settlementOps = await operations(settledSale.id);
    expect(settlementOps.map((row) => row['operation']), contains('payment_cache_update'));
    for (final row in <Map<String, Object?>>[
      ...cancellationOps,
      ...returnOps,
      ...editOps,
      ...settlementOps,
    ]) {
      expect((row['is_synced'] as num).toInt(), 0);
      expect(row['queue_status'], 'pending');
    }
  });
}

  testWidgets('AUD-T01C-W01-0037 invoice history is denied without sales view permission',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await _postCreditSale(store);
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w01-no-sales-view',
        fullName: 'W01 no sales view',
        username: 'w01-no-sales-view',
        passwordHash: '',
        roleId: 'w01-no-sales-view-role',
      ),
      currentRole: 'w01-no-sales-view-role',
      permissions: <String>{},
      rememberLogin: false,
    );
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    expect(find.text(tr.text('no_access_sales_data')), findsOneWidget);
    expect(find.text(tr.text('recent_invoices')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('AUD-T01C-W01-0038 invoice PDF sharing works from a reopened sale',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final reopened = await _reopenPersistedSalesStore();
    addTearDown(() => _closeReopenedSalesStore(reopened));
    final persistedSale = reopened.commerce.sales.singleWhere(
      (candidate) => candidate.id == sale.id,
    );
    final sharedFiles = <Map<String, Object?>>[];
    const channel = MethodChannel('net.nfet.printing');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'sharePdf') return null;
      sharedFiles.add(Map<String, Object?>.from(call.arguments as Map));
      return 1;
    });
    try {
      await InvoicePdfService.shareInvoice(
        sale: persistedSale,
        profile: reopened.runtime.profile,
        locale: const Locale('en'),
      );
    } finally {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
    expect(sharedFiles, hasLength(1));
    expect(sharedFiles.single['name'], '${sale.invoiceNo}.pdf');
    final bytes = sharedFiles.single['doc'] as List<int>;
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('AUD-T01C-W01-0039 printing a sale return delivers a valid credit-note PDF',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final note = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    expect(note.total, 10);
    final before = await _businessSnapshot();
    final printed = <Map<String, Object?>>[];
    final documents = <Uint8List>[];
    const channel = MethodChannel('net.nfet.printing');
    final messenger = TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger;
    const codec = StandardMethodCodec();

    Future<ByteData?> platformCall(MethodCall call) async {
      final completer = Completer<ByteData?>();
      await messenger.handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(call),
        completer.complete,
      );
      return completer.future;
    }

    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'printPdf') return null;
      final arguments = Map<String, Object?>.from(call.arguments as Map);
      printed.add(arguments);
      final layoutReply = await platformCall(MethodCall('onLayout', <String, Object?>{
        'job': arguments['job'],
        'width': 595.0,
        'height': 842.0,
        'marginLeft': 0.0,
        'marginTop': 0.0,
        'marginRight': 0.0,
        'marginBottom': 0.0,
      }));
      final document = codec.decodeEnvelope(layoutReply!) as Uint8List;
      documents.add(document);
      await platformCall(MethodCall('onCompleted', <String, Object?>{
        'job': arguments['job'],
        'completed': true,
      }));
      return 1;
    });
    try {
      await InvoicePdfService.printSaleReturn(
        context: null,
        creditNote: note,
        profile: store.runtime.profile,
        locale: const Locale('en'),
      );
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
    expect(printed, hasLength(1));
    expect(printed.single['name'], note.creditNoteNo);
    expect(documents, hasLength(1));
    expect(String.fromCharCodes(documents.single.take(5)), '%PDF-');
    expect(await _businessSnapshot(), before);
  });

  test('AUD-T01C-W01-0040 printing a sale invoice delivers the invoice PDF',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final before = await _businessSnapshot();
    final printed = <Map<String, Object?>>[];
    final documents = <Uint8List>[];
    const channel = MethodChannel('net.nfet.printing');
    final messenger = TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger;
    const codec = StandardMethodCodec();

    Future<ByteData?> platformCall(MethodCall call) async {
      final completer = Completer<ByteData?>();
      await messenger.handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(call),
        completer.complete,
      );
      return completer.future;
    }

    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'printPdf') return null;
      final arguments = Map<String, Object?>.from(call.arguments as Map);
      printed.add(arguments);
      final layoutReply = await platformCall(MethodCall('onLayout', <String, Object?>{
        'job': arguments['job'],
        'width': 595.0,
        'height': 842.0,
        'marginLeft': 0.0,
        'marginTop': 0.0,
        'marginRight': 0.0,
        'marginBottom': 0.0,
      }));
      documents.add(codec.decodeEnvelope(layoutReply!) as Uint8List);
      await platformCall(MethodCall('onCompleted', <String, Object?>{
        'job': arguments['job'],
        'completed': true,
      }));
      return 1;
    });
    try {
      await InvoicePdfService.printInvoice(
        context: null,
        sale: sale,
        profile: store.runtime.profile,
        locale: const Locale('en'),
      );
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
    expect(printed, hasLength(1));
    expect(printed.single['name'], sale.invoiceNo);
    expect(documents, hasLength(1));
    expect(String.fromCharCodes(documents.single.take(5)), '%PDF-');
    expect(await _businessSnapshot(), before);
  });

  test('AUD-T01C-W01-0041 cancelled invoice sharing leaves sale unchanged',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final before = await _businessSnapshot();
    var shareCalls = 0;
    const channel = MethodChannel('net.nfet.printing');
    final messenger = TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'sharePdf') shareCalls += 1;
      return 0;
    });
    try {
      await InvoicePdfService.shareInvoice(
        sale: sale,
        profile: store.runtime.profile,
        locale: const Locale('en'),
      );
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
    expect(shareCalls, 1);
    expect(await _businessSnapshot(), before);
  });

  test('AUD-T01C-W01-0042 cancelled sale invoice print leaves ledger unchanged',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final before = await _businessSnapshot();
    var printCalls = 0;
    const channel = MethodChannel('net.nfet.printing');
    final messenger = TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger;
    const codec = StandardMethodCodec();
    Future<void> completeJob(int job) async {
      final completer = Completer<ByteData?>();
      await messenger.handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(MethodCall('onCompleted', <String, Object?>{
          'job': job,
          'completed': false,
        })),
        completer.complete,
      );
      await completer.future;
    }

    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'printPdf') return null;
      printCalls += 1;
      await completeJob((call.arguments as Map)['job'] as int);
      return 1;
    });
    try {
      await InvoicePdfService.printInvoice(
        context: null,
        sale: sale,
        profile: store.runtime.profile,
        locale: const Locale('en'),
      );
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
    expect(printCalls, 1);
    expect(await _businessSnapshot(), before);
  });

  test('AUD-T01C-W01-0043 cancelled credit-note print leaves return unchanged',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final note = await store.commerce.returnSale(
      sale.id,
      returnedQuantities: const <String, double>{_productId: 1},
    );
    final before = await _businessSnapshot();
    var printCalls = 0;
    const channel = MethodChannel('net.nfet.printing');
    final messenger = TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger;
    const codec = StandardMethodCodec();
    Future<void> completeJob(int job) async {
      final completer = Completer<ByteData?>();
      await messenger.handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(MethodCall('onCompleted', <String, Object?>{
          'job': job,
          'completed': false,
        })),
        completer.complete,
      );
      await completer.future;
    }

    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'printPdf') return null;
      printCalls += 1;
      await completeJob((call.arguments as Map)['job'] as int);
      return 1;
    });
    try {
      await InvoicePdfService.printSaleReturn(
        context: null,
        creditNote: note,
        profile: store.runtime.profile,
        locale: const Locale('en'),
      );
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
    expect(printCalls, 1);
    expect(await _businessSnapshot(), before);
  });

  testWidgets('AUD-T01C-W01-0044 cleared draft remains empty after SQLite restart',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('clear_cart')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.text('clear')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('items: 0'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final reopened = await _reopenPersistedSalesStore();
    addTearDown(() => _closeReopenedSalesStore(reopened));
    await tester.pumpWidget(_salesHost(reopened));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('items: 0'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(await reopened.inventory.totalStockFromSqlite(_productId), 10);
    expect(await _businessSnapshot().then((snapshot) => snapshot['sales']), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0045 unposted cart add and quantity change do not survive restart',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('increase_qty')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.widget<TextFormField>(find.byType(TextFormField).first).initialValue,
        '2');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final reopened = await _reopenPersistedSalesStore();
    addTearDown(() => _closeReopenedSalesStore(reopened));
    await tester.pumpWidget(_salesHost(reopened));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('items: 0'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(await reopened.inventory.totalStockFromSqlite(_productId), 10);
    expect(await _businessSnapshot().then((snapshot) => snapshot['sales']), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0046 removing the last draft line stays empty after restart',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('delete')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('items: 0'), findsOneWidget);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final reopened = await _reopenPersistedSalesStore();
    addTearDown(() => _closeReopenedSalesStore(reopened));
    await tester.pumpWidget(_salesHost(reopened));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('items: 0'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(await reopened.inventory.totalStockFromSqlite(_productId), 10);
    expect(await _businessSnapshot().then((snapshot) => snapshot['sales']), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0047 restored held cart posts sale inventory and ledger effects',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 cross-module hold');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.textContaining('Restore (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('W01 cross-module hold'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('W01-COFFEE'), findsOneWidget);
    await tester.tap(
      find.widgetWithText(FilledButton, tr.text('continue_payment')),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(ChoiceChip, tr.text('payment_card')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(
      find.widgetWithText(FilledButton, tr.text('confirm_payment')),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(store.commerce.sales, hasLength(1));
    final posted = store.commerce.sales.single;
    expect(posted.total, 10);
    expect(posted.items.single.productId, _productId);
    expect(await store.inventory.totalStockFromSqlite(_productId), 9);
    final journal = await _saleJournal('sale', posted.id);
    expect(journal, hasLength(4));
    final debit = journal.fold<double>(
      0,
      (sum, line) => sum + (line['debit'] as num).toDouble(),
    );
    final credit = journal.fold<double>(
      0,
      (sum, line) => sum + (line['credit'] as num).toDouble(),
    );
    expect(debit, 14);
    expect(credit, 14);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0048 replayed held-cart deletion removes one row once',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 replay delete');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.textContaining('Restore (1)'));
    await tester.pumpAndSettle();
    final deleteAction = tester
        .widget<IconButton>(find.byTooltip(tr.text('delete')))
        .onPressed!;
    deleteAction();
    deleteAction();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('W01 replay delete'), findsNothing);
    expect(find.textContaining('Restore (1)'), findsNothing);
    await tester.tap(find.text(tr.text('close')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await LocalDatabaseService.flushPendingWrites();
    expect(await LocalDatabaseService.getString('sale_held_carts_v1'), '[]');
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0049 racing held-cart deletions preserve both removals',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    for (final name in <String>['W01 race one', 'W01 race two']) {
      await tester.tap(find.text('Coffee').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, name);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }
    await tester.tap(find.textContaining('Restore (2)'));
    await tester.pumpAndSettle();
    final deleteActions = tester
        .widgetList<IconButton>(find.byTooltip(tr.text('delete')))
        .map((button) => button.onPressed!)
        .toList();
    expect(deleteActions, hasLength(2));
    deleteActions[0]();
    deleteActions[1]();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(tr.text('close')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await LocalDatabaseService.flushPendingWrites();
    expect(find.text('W01 race one'), findsNothing);
    expect(find.text('W01 race two'), findsNothing);
    expect(find.textContaining('Restore (2)'), findsNothing);
    expect(await LocalDatabaseService.getString('sale_held_carts_v1'), '[]');
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0050 concurrent held-cart restore consumes one cart once',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 race restore');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.textContaining('Restore (1)'));
    await tester.pumpAndSettle();
    final row = find.ancestor(
      of: find.text('W01 race restore'),
      matching: find.byType(ListTile),
    ).first;
    final restoreAction = tester.widget<ListTile>(row).onTap!;
    restoreAction();
    restoreAction();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('W01-COFFEE'), findsOneWidget);
    expect(tester.widget<TextFormField>(find.byType(TextFormField).first).initialValue,
        '1');
    expect(find.textContaining('Restore (1)'), findsNothing);
    await LocalDatabaseService.flushPendingWrites();
    expect(await LocalDatabaseService.getString('sale_held_carts_v1'), '[]');
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0051 repeated hold and restore keeps one cart line',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    for (var cycle = 0; cycle < 2; cycle += 1) {
      await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'W01 replay cart');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.textContaining('Restore (1)'), findsOneWidget);
      await tester.tap(find.textContaining('Restore (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('W01 replay cart'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.widget<TextFormField>(find.byType(TextFormField).first).initialValue,
          '1');
      expect(find.textContaining('Restore ('), findsNothing);
    }
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0052 concurrent quick-grid saves persist one tile',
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
    await tester.enterText(find.byType(TextField).last, 'W01 concurrent');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final saveAction = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, tr.text('save')))
        .onPressed!;
    saveAction();
    saveAction();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await LocalDatabaseService.flushPendingWrites();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('W01 concurrent'), findsOneWidget);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0053 stale inactive quick product cannot enter cart',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    final product = store.catalog.productById(_productId)!;
    await store.catalog.addOrUpdateProduct(product.copyWith(isActive: false));
    await LocalDatabaseService.setString(
      'sale_quick_product_pages_v1',
      '[{"name":"W01 stale","slots":[{"productId":"w01-coffee","shortName":"W01 stale"}]}]',
    );
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    expect(find.text('W01 stale'), findsNothing);
    expect(find.textContaining('items: 0'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, tr.text('edit_layout')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Coffee'), findsNothing);
    expect(find.text('W01 stale'), findsNothing);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0054 failed held-cart save preserves active draft',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    const key = 'sale_held_carts_v1';
    await LocalDatabaseService.setString(key, '[]');
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TRIGGER w01_fail_held_cart_insert
      BEFORE INSERT ON local_key_values
      WHEN NEW.key = 'sale_held_carts_v1'
      BEGIN SELECT RAISE(ABORT, 'injected held-cart save failure'); END;
    ''');
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 failed hold');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final saveError = tester.takeException();
    await db.customStatement('DROP TRIGGER w01_fail_held_cart_insert');
    expect(saveError, isNotNull);
    expect(await LocalDatabaseService.getString(key), '[]');
    expect(find.textContaining('W01-COFFEE'), findsOneWidget);
    expect(tester.widget<TextFormField>(find.byType(TextFormField).first).initialValue,
        '1');
    final activeAfterFailure = jsonDecode(
        LocalDatabaseService.getString('sale_active_draft_v1')!) as Map;
    expect((activeAfterFailure['items'] as List), hasLength(1));
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);

    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 retry hold');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    final heldAfterRetry = jsonDecode(
        LocalDatabaseService.getString(key)!) as List<dynamic>;
    final activeAfterRetry = jsonDecode(
        LocalDatabaseService.getString('sale_active_draft_v1')!) as Map;
    expect(heldAfterRetry, hasLength(1));
    expect(activeAfterRetry['items'], isEmpty);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('Restore (1)'), findsOneWidget);
    expect(find.textContaining('W01-COFFEE'), findsNothing);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
  });

  testWidgets('AUD-T01C-W01-0055 failed restore preserves held cart record',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 failed restore');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    const key = 'sale_held_carts_v1';
    final heldBefore = await LocalDatabaseService.getString(key);
    expect(heldBefore, isNotNull);
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TRIGGER w01_fail_held_restore
      BEFORE INSERT ON local_key_values
      WHEN NEW.key = 'sale_held_carts_v1'
      BEGIN SELECT RAISE(ABORT, 'injected held-cart restore failure'); END;
    ''');
    await tester.tap(find.textContaining('Restore (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('W01 failed restore'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final restoreError = tester.takeException();
    await db.customStatement('DROP TRIGGER w01_fail_held_restore');
    expect(restoreError, isNotNull);
    expect(await LocalDatabaseService.getString(key), heldBefore);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('Restore (1)'), findsOneWidget);
    expect(find.text('W01 failed restore'), findsNothing);
    expect(find.textContaining('items: 0'), findsOneWidget);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
  });

  testWidgets('AUD-T01C-W01-0056 failed held-cart delete preserves persisted row',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 failed delete');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    const key = 'sale_held_carts_v1';
    final heldBefore = await LocalDatabaseService.getString(key);
    expect(heldBefore, isNotNull);
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TRIGGER w01_fail_held_delete
      BEFORE INSERT ON local_key_values
      WHEN NEW.key = 'sale_held_carts_v1'
      BEGIN SELECT RAISE(ABORT, 'injected held-cart delete failure'); END;
    ''');
    await tester.tap(find.textContaining('Restore (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr.text('delete')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final deleteError = tester.takeException();
    await db.customStatement('DROP TRIGGER w01_fail_held_delete');
    expect(deleteError, isNotNull);
    expect(await LocalDatabaseService.getString(key), heldBefore);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('Restore (1)'), findsOneWidget);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
  });

  testWidgets('AUD-T01C-W01-0057 racing hold requests store one active cart',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final holdAction = tester
        .widget<TextButton>(find.widgetWithText(TextButton, tr.text('hold')))
        .onPressed!;
    holdAction();
    holdAction();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(AlertDialog), findsNWidgets(2));
    final nameFields = find.byType(TextField);
    expect(nameFields, findsNWidgets(2));
    await tester.enterText(nameFields.first, 'W01 concurrent hold A');
    await tester.enterText(nameFields.last, 'W01 concurrent hold B');
    final holdButtons = find.widgetWithText(FilledButton, tr.text('hold'));
    expect(holdButtons, findsNWidgets(2));
    await tester.tap(holdButtons.last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await LocalDatabaseService.flushPendingWrites();
    final stored = jsonDecode(
      (await LocalDatabaseService.getString('sale_held_carts_v1')) ?? '[]',
    ) as List<dynamic>;
    expect(stored, hasLength(1));
    expect((stored.single as Map<String, dynamic>)['items'], hasLength(1));
    expect(find.textContaining('items: 0'), findsOneWidget);
  });

  testWidgets('AUD-T01C-W01-0058 failed quick-grid save keeps prior mapping',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    const key = 'sale_quick_product_pages_v1';
    const previousMapping =
        '[{"name":"W01 stable","slots":[{"productId":"w01-coffee","shortName":"W01 stable"}]}]';
    await LocalDatabaseService.setString(key, previousMapping);
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    expect(find.text('W01 stable'), findsOneWidget);
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TRIGGER w01_fail_quick_grid_save
      BEFORE INSERT ON local_key_values
      WHEN NEW.key = 'sale_quick_product_pages_v1'
      BEGIN SELECT RAISE(ABORT, 'injected quick-grid save failure'); END;
    ''');
    await tester.tap(find.widgetWithText(TextButton, tr.text('edit_layout')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Coffee').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField).last, 'W01 uncommitted');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final saveError = tester.takeException();
    await db.customStatement('DROP TRIGGER w01_fail_quick_grid_save');
    expect(saveError, isNotNull);
    expect(await LocalDatabaseService.getString(key), previousMapping);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
  });

  testWidgets('AUD-T01C-W01-0059 view-only role cannot edit quick-grid layout',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w01-view-only-layout',
        fullName: 'W01 view only',
        username: 'w01-view-only-layout',
        passwordHash: '',
        roleId: 'w01-view-only-layout-role',
      ),
      currentRole: 'w01-view-only-layout-role',
      permissions: const <String>{'sales.view'},
      rememberLogin: false,
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    final before = await LocalDatabaseService.getString('sale_quick_product_pages_v1');
    await tester.tap(find.widgetWithText(TextButton, tr.text('edit_layout')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.widgetWithText(FilledButton, tr.text('save')), findsNothing);
    expect(await LocalDatabaseService.getString('sale_quick_product_pages_v1'), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AUD-T01C-W01-0060 view-only role cannot change cart quantity',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w01-view-only-quantity',
        fullName: 'W01 view only',
        username: 'w01-view-only-quantity',
        passwordHash: '',
        roleId: 'w01-view-only-quantity-role',
      ),
      currentRole: 'w01-view-only-quantity-role',
      permissions: const <String>{'sales.view'},
      rememberLogin: false,
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('increase_qty')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.widget<TextFormField>(find.byType(TextFormField).first).initialValue,
        '1');
    expect(find.textContaining('10.00'), findsWidgets);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
  });

  testWidgets('AUD-T01C-W01-0061 view-only role cannot remove cart line',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w01-view-only-remove',
        fullName: 'W01 view only',
        username: 'w01-view-only-remove',
        passwordHash: '',
        roleId: 'w01-view-only-remove-role',
      ),
      currentRole: 'w01-view-only-remove-role',
      permissions: const <String>{'sales.view'},
      rememberLogin: false,
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('delete')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('W01-COFFEE'), findsOneWidget);
    expect(tester.widget<TextFormField>(find.byType(TextFormField).first).initialValue,
        '1');
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
  });

  testWidgets('AUD-T01C-W01-0062 view-only role cannot delete held cart',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _openSalesFixture();
    await tester.pumpWidget(_salesHost(store));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Coffee').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'W01 permission held');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.textContaining('Restore (1)'));
    await tester.pumpAndSettle();
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w01-view-only-delete-held',
        fullName: 'W01 view only',
        username: 'w01-view-only-delete-held',
        passwordHash: '',
        roleId: 'w01-view-only-delete-held-role',
      ),
      currentRole: 'w01-view-only-delete-held-role',
      permissions: const <String>{'sales.view'},
      rememberLogin: false,
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('delete')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('W01 permission held'), findsOneWidget);
    expect(find.textContaining('Restore (1)'), findsOneWidget);
    expect(await store.inventory.totalStockFromSqlite(_productId), 10);
  });
