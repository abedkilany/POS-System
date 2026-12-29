import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/warehouse.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'r17-w2-10-restart-cart-product';
const _productName = 'Restart Cart Fixture';
const _quickPagesKey = 'sale_quick_product_pages_v1';
const _activeCartKey = 'sale_active_draft_v1';

Future<Map<String, Object?>> _physicalSnapshot() async {
  final db = SqliteMigrationManager.database!;
  final sales = await db.customSelect('select count(*) as row_count from sales').getSingle();
  final saleItems = await db.customSelect('select count(*) as row_count from sale_items').getSingle();
  final stockMovements = await db.customSelect(
    'select count(*) as row_count from stock_movements where product_id = ?',
    variables: <Variable<Object>>[Variable<String>(_productId)],
  ).getSingle();
  final inventoryQuantity = await support.sqliteWarehouseQuantity(
    productId: _productId,
    warehouseId: Warehouse.defaultId,
    storeId: 'ST-PHASE5',
  );
  return <String, Object?>{
    'sales': sales.data['row_count'],
    'saleItems': saleItems.data['row_count'],
    'stockMovements': stockMovements.data['row_count'],
    'inventoryQuantity': inventoryQuantity,
  };
}

Future<void> _pumpSalesPage(WidgetTester tester, AppStore store) async {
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('unposted quick-grid cart draft and quantity survive SQLite reopen', (tester) async {
    tester.view.physicalSize = const Size(760, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final AppStore firstStore =
        (await tester.runAsync<AppStore>(support.readyPhase5SqliteStore))!;
    await tester.runAsync(() => firstStore.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: _productId,
            code: 'R17-RESTART-CART',
            name: _productName,
            stock: 8,
            price: 12,
            cost: 5,
          ),
        ));
    final quickPages = jsonEncode(<Map<String, Object?>>[
      <String, Object?>{
        'name': 'Favorites',
        'slots': <Map<String, Object?>>[
          <String, Object?>{'productId': _productId, 'shortName': _productName},
          ...List<Map<String, Object?>>.generate(
            11,
            (_) => <String, Object?>{'productId': null, 'shortName': null},
          ),
        ],
      },
    ]);
    await LocalDatabaseService.setString(_quickPagesKey, quickPages);
    final before = await tester.runAsync(_physicalSnapshot);

    await _pumpSalesPage(tester, firstStore);
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text(tr.text('quick_products')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(_productName).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(_productName).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('close')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.runAsync(LocalDatabaseService.flushPendingWrites);

    final savedDraft = jsonDecode(LocalDatabaseService.getString(_activeCartKey)!)
        as Map<String, dynamic>;
    expect(savedDraft['version'], 1);
    expect((savedDraft['items'] as List).single['productId'], _productId);
    expect((savedDraft['items'] as List).single['quantity'], 2.0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await support.shutdownPhase5SqliteStoreForTesting();
      final status = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(status.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      await LocalDatabaseService.initialize();
    });
    final AppStore restartedStore = AppStore();
    await tester.runAsync(() async {
      await restartedStore.runtime.initialize();
      await restartedStore.runtime.ensureHeavyDataLoaded(failOnError: true);
      expect(await restartedStore.security.login('owner', 'OwnerPass123'), isTrue);
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await restartedStore.runtime.prepareForShutdown();
        restartedStore.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
      });
    });

    await _pumpSalesPage(tester, restartedStore);
    expect(find.text(_productName), findsOneWidget);
    final cartQuantityFields = tester.widgetList<TextFormField>(find.byType(TextFormField))
        .where((field) => field.key is ValueKey &&
            (field.key as ValueKey).value.toString().startsWith('cart_quantity_'))
        .toList();
    expect(cartQuantityFields, hasLength(1));
    expect(cartQuantityFields.single.initialValue, '2');
    expect(
      tester.widget<FilledButton>(
        find.byKey(const ValueKey('SalesContinuePaymentMobile')),
      ).onPressed,
      isNotNull,
    );
    expect(await tester.runAsync(_physicalSnapshot), before);
    expect(LocalDatabaseService.getString(_quickPagesKey), quickPages);
  });
}
