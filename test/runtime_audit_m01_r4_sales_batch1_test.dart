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
}

