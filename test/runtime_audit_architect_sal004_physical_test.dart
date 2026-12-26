import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SAL004-PHYSICAL-READS-WRITES
  testWidgets('clear cart changes no durable sale or ledger rows',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = (await tester.runAsync(() async {
      final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'm01-w3-sal004-physical-product',
        code: 'W3-SAL004-PHYSICAL',
        name: 'Clear cart physical probe',
        stock: 5,
        price: 13,
        cost: 4,
      ),
    );
    await store.commerce.createSale(
      customerName: 'Existing sale for no-delta probe',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(productId: 'm01-w3-sal004-physical-product',
            productName: 'Clear cart physical probe', unitPrice: 13, quantity: 1),
      ],
    );
    await store.security.applySessionUser(
      activeUser: store.security.activeUser!,
      currentRole: 'M01 W3 cashier',
      permissions: <String>{AppPermission.salesCreate},
      rememberLogin: false,
    );
      return store;
    }))!;

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Clear cart physical probe').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    Future<Map<String, List<Map<String, dynamic>>>> durableRows() async {
      final db = SqliteMigrationManager.database!;
      final snapshot = <String, List<Map<String, dynamic>>>{};
      for (final table in <String>[
        'sales', 'sale_items', 'account_transactions', 'products',
        'stock_movements', 'journal_entries', 'journal_lines',
        'sync_events', 'pending_sync_changes', 'sync_queue',
      ]) {
        final rows = await db.customSelect('SELECT * FROM $table ORDER BY id').get();
        snapshot[table] = rows.map((row) => row.data).toList();
      }
      return snapshot;
    }

    final before = (await tester.runAsync(durableRows))!;
    expect(before['sales'], isNotEmpty);
    expect(before['sale_items'], isNotEmpty);
    expect(find.text('${tr.text('items')}: 1'), findsOneWidget);
    await tester.tap(find.text(tr.text('clear_cart')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(tr.text('clear')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final after = (await tester.runAsync(durableRows))!;

    expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
    expect(after, before);
    expect(tester.takeException(), isNull);
  });
}
