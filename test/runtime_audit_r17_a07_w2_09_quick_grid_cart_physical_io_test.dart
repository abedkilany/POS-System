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

Future<Map<String, Object?>> _physicalSnapshot(String productId) async {
  final db = SqliteMigrationManager.database!;
  final sales = await db.customSelect(
    'select count(*) as row_count from sales',
  ).getSingle();
  final saleItems = await db.customSelect(
    'select count(*) as row_count from sale_items',
  ).getSingle();
  final stockMovements = await db.customSelect(
    'select count(*) as row_count from stock_movements where product_id = ?',
    variables: <Variable<Object>>[Variable<String>(productId)],
  ).getSingle();
  final inventoryQuantity = await support.sqliteWarehouseQuantity(
    productId: productId,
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('quick tile adds only an in-memory cart line before save', (tester) async {
    tester.view.physicalSize = const Size(760, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final AppStore store =
        (await tester.runAsync<AppStore>(support.readyPhase5SqliteStore))!;
    const productId = 'r17-w2-09-quick-cart-product';
    const productName = 'Quick Cart Fixture';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId,
      code: 'R17-QUICK-CART',
      name: productName,
      stock: 8,
      price: 12,
      cost: 5,
    ));
    const quickPagesKey = 'sale_quick_product_pages_v1';
    final quickPages = jsonEncode(<Map<String, Object?>>[
      <String, Object?>{
        'name': 'Favorites',
        'slots': <Map<String, Object?>>[
          <String, Object?>{'productId': productId, 'shortName': productName},
          ...List<Map<String, Object?>>.generate(
            11,
            (_) => <String, Object?>{'productId': null, 'shortName': null},
          ),
        ],
      },
    ]);
    await LocalDatabaseService.setString(quickPagesKey, quickPages);
    final before = await _physicalSnapshot(productId);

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
    final continuePayment = find.byKey(const ValueKey('SalesContinuePaymentMobile'));
    expect(tester.widget<FilledButton>(continuePayment).onPressed, isNull);

    await tester.tap(find.text(tr.text('quick_products')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(productName).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('close')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(tester.widget<FilledButton>(continuePayment).onPressed, isNotNull);
    expect(find.text(productName), findsOneWidget);
    final after = await _physicalSnapshot(productId);
    expect(after, before);
    expect(LocalDatabaseService.getString(quickPagesKey), quickPages);
  });
}
