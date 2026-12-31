import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/inventory_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _inventoryHarness(AppStore store, {Key? key}) => MaterialApp(
      key: key,
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: InventoryPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  testWidgets(
    'AUD-T01C-M02-W1-INV-021 warehouse view reads exact scoped balances',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 't01c-m02-w1-warehouse-balance-product',
        code: 'M02-W1-BALANCE',
        name: 'M02 W1 balance item',
        stock: 0,
        cost: 3,
      );
      await store.catalog.addOrUpdateProduct(product);
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W1 counted depot',
        code: 'M02-W1-DEPOT',
      );
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: warehouse.id,
        quantityDelta: 8,
        reason: 'M02 W1 warehouse balance fixture',
      );
      final database = SqliteMigrationManager.database!;
      final durableRows = await database.customSelect(
        '''
        SELECT quantity FROM warehouse_inventory
        WHERE store_id = ? AND warehouse_id = ? AND product_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>(store.runtime.identity.storeId),
          Variable<String>(warehouse.id),
          Variable<String>(product.id),
        ],
      ).get();

      expect(durableRows, hasLength(1));
      expect(durableRows.single.read<double>('quantity'), 8);
      expect(
        await store.inventory.warehouseStockFromSqlite(
          product.id,
          warehouseId: warehouse.id,
        ),
        8,
      );
      expect(
        await store.inventory.warehouseStockFromSqlite(
          't01c-m02-w1-absent-product',
          warehouseId: warehouse.id,
        ),
        0,
      );
      expect(
        await store.inventory.warehouseStockFromSqlite(
          product.id,
          warehouseId: 't01c-m02-w1-absent-warehouse',
        ),
        0,
      );
      final balances = await store.inventory.warehouseStockBalancesFromSqlite();
      expect(balances[warehouse.id]?[product.id], 8);

      await tester.pumpWidget(_inventoryHarness(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Warehouses').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(warehouse.name));
      await tester.pumpAndSettle();
      expect(find.text(product.name), findsOneWidget);
      expect(find.text('8.0'), findsOneWidget);

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-warehouse-reader',
          fullName: 'Warehouse reader',
          username: 'm02-w1-warehouse-reader',
          passwordHash: '',
          roleId: 'm02-w1-warehouse-reader',
          extraPermissions: <String>{AppPermission.inventoryView},
        ),
        currentRole: 'Warehouse reader',
        permissions: const <String>{AppPermission.inventoryView},
        rememberLogin: false,
      );
      await tester.pumpWidget(
        _inventoryHarness(store, key: const ValueKey<String>('read-only')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Warehouses').last);
      await tester.pumpAndSettle();
      expect(find.text('Create warehouse'), findsNothing);
      expect(find.text(product.name), findsNothing);
      expect(find.text('8.0'), findsNothing);
    },
  );
}
