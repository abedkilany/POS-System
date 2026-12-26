import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/warehouse_transfer_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _transferHarness(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: WarehouseTransferPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-INV-031-R-01 removing transfer draft line leaves no order or stock change',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w1-inv031-draft-product',
        code: 'M02-W1-INV031',
        name: 'INV-031 transfer draft product',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(product);
      final source = await store.inventory.createWarehouse(
        name: 'M02 W1 remove source',
        code: 'M02-W1-RS',
      );
      final destination = await store.inventory.createWarehouse(
        name: 'M02 W1 remove destination',
        code: 'M02-W1-RD',
      );
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: source.id,
        quantityDelta: 7,
        reason: 'INV-031 draft removal fixture',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-inv031-drafter',
          fullName: 'Transfer draft editor',
          username: 'm02-w1-inv031-drafter',
          passwordHash: '',
          roleId: 'm02-w1-inv031-drafter-role',
        ),
        currentRole: 'Transfer draft editor',
        permissions: const <String>{AppPermission.inventoryWarehousesManage},
        rememberLogin: false,
      );

      await tester.pumpWidget(_transferHarness(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text(product.name).first);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      expect(find.text(product.name), findsWidgets);
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline), findsNothing);

      final database = SqliteMigrationManager.database!;
      final transferOrders = await database.customSelect(
        '''SELECT id FROM warehouse_transfer_orders
           WHERE from_warehouse_id = ? AND to_warehouse_id = ? AND deleted_at = '' ''',
        variables: <Variable<Object>>[
          Variable<String>(source.id),
          Variable<String>(destination.id),
        ],
      ).get();
      expect(transferOrders, isEmpty);
      expect(
        await store.inventory.warehouseStockFromSqlite(
          product.id,
          warehouseId: source.id,
        ),
        7,
      );
    },
  );
}
