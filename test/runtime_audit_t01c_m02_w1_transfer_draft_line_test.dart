import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/warehouse_transfer_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product.dart';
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

  // Static T01c witness only; execution evidence remains NOT_RUN.
  testWidgets(
    'AUD-T01C-M02-W1-INV-032 draft line quantity and unit update the base total',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w1-transfer-draft-product',
        code: 'M02-W1-TRANSFER-DRAFT',
        name: 'M02 W1 transfer draft product',
        stock: 0,
      ).copyWith(
        saleUnits: const <ProductSaleUnit>[
          ProductSaleUnit(
            id: 'case-of-six',
            name: 'case',
            conversionToBase: 6,
            price: 60,
          ),
        ],
      );
      await store.catalog.addOrUpdateProduct(product);
      final source = await store.inventory.createWarehouse(
        name: 'M02 W1 draft source',
        code: 'M02-W1-DS',
      );
      final destination = await store.inventory.createWarehouse(
        name: 'M02 W1 draft destination',
        code: 'M02-W1-DD',
      );
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: source.id,
        quantityDelta: 12,
        reason: 'M02 W1 draft line fixture',
      );
      final database = SqliteMigrationManager.database!;
      final orderRowsBefore = await database.customSelect(
        '''
        SELECT id FROM warehouse_transfer_orders
        WHERE from_warehouse_id = ? AND to_warehouse_id = ? AND deleted_at = ''
        ''',
        variables: [
          Variable<String>(source.id),
          Variable<String>(destination.id),
        ],
      ).get();
      final stockBefore = await database.customSelect(
        '''
        SELECT COALESCE(SUM(quantity), 0) AS quantity
        FROM inventory_batch_balances
        WHERE product_id = ? AND warehouse_id = ?
        ''',
        variables: [
          Variable<String>(product.id),
          Variable<String>(source.id),
        ],
      ).getSingle();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-transfer-drafter',
          fullName: 'Transfer drafter',
          username: 'm02-w1-transfer-drafter',
          passwordHash: '',
          roleId: 'm02-w1-transfer-drafter',
        ),
        currentRole: 'm02-w1-transfer-drafter',
        permissions: const <String>{AppPermission.inventoryWarehousesManage},
        rememberLogin: false,
      );

      await tester.pumpWidget(_transferHarness(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text(product.name).first);
      await tester.pumpAndSettle();

      final unitDropdown = find.byType(DropdownButtonFormField<String>).last;
      await tester.tap(unitDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('case').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<DropdownButtonFormField<String>>(unitDropdown).initialValue,
        'case-of-six',
      );
      expect(find.textContaining('Available: 2 case'), findsOneWidget);

      final quantityField = find.byType(TextField).at(1);
      await tester.enterText(quantityField, '2');
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(quantityField).controller?.text,
        '2',
      );
      expect(find.textContaining('Total: 12'), findsOneWidget);
      await tester.enterText(quantityField, '1');
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(quantityField).controller?.text,
        '1',
      );
      expect(find.textContaining('Total: 6'), findsOneWidget);
      final orderRowsAfter = await database.customSelect(
        '''
        SELECT id FROM warehouse_transfer_orders
        WHERE from_warehouse_id = ? AND to_warehouse_id = ? AND deleted_at = ''
        ''',
        variables: [
          Variable<String>(source.id),
          Variable<String>(destination.id),
        ],
      ).get();
      final stockAfter = await database.customSelect(
        '''
        SELECT COALESCE(SUM(quantity), 0) AS quantity
        FROM inventory_batch_balances
        WHERE product_id = ? AND warehouse_id = ?
        ''',
        variables: [
          Variable<String>(product.id),
          Variable<String>(source.id),
        ],
      ).getSingle();
      expect(orderRowsBefore, isEmpty);
      expect(orderRowsAfter, hasLength(orderRowsBefore.length));
      expect(
        stockBefore.read<double>('quantity'),
        12,
      );
      expect(
        stockAfter.read<double>('quantity'),
        stockBefore.read<double>('quantity'),
      );
    },
  );

  testWidgets(
    'AUD-T01C-M02-W1-INV-032 overstock draft is rejected without creating an order',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w1-transfer-boundary-product',
        code: 'M02-W1-TRANSFER-BOUNDARY',
        name: 'M02 W1 transfer boundary product',
        stock: 0,
      ).copyWith(
        saleUnits: const <ProductSaleUnit>[
          ProductSaleUnit(
            id: 'boundary-case-of-six',
            name: 'case',
            conversionToBase: 6,
            price: 60,
          ),
        ],
      );
      await store.catalog.addOrUpdateProduct(product);
      final source = await store.inventory.createWarehouse(
        name: 'M02 W1 boundary source',
        code: 'M02-W1-BS',
      );
      await store.inventory.createWarehouse(
        name: 'M02 W1 boundary destination',
        code: 'M02-W1-BD',
      );
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: source.id,
        quantityDelta: 12,
        reason: 'M02 W1 transfer overstock boundary fixture',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-transfer-boundary-drafter',
          fullName: 'Transfer boundary drafter',
          username: 'm02-w1-transfer-boundary-drafter',
          passwordHash: '',
          roleId: 'm02-w1-transfer-boundary-drafter',
        ),
        currentRole: 'm02-w1-transfer-boundary-drafter',
        permissions: const <String>{AppPermission.inventoryWarehousesManage},
        rememberLogin: false,
      );

      await tester.pumpWidget(_transferHarness(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text(product.name).first);
      await tester.pumpAndSettle();
      final unitDropdown = find.byType(DropdownButtonFormField<String>).last;
      await tester.tap(unitDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('case').last);
      await tester.pumpAndSettle();

      final quantityField = find.byType(TextField).at(1);
      await tester.enterText(quantityField, '3');
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(quantityField).decoration?.errorText,
        'Max 2',
      );
      final tr = AppLocalizations.of(
        tester.element(find.byType(WarehouseTransferPage)),
      );
      await tester.tap(find.text(tr.text('complete_transfer_order')));
      await tester.pumpAndSettle();

      expect(
        find.text('Insufficient stock for ${product.name}.'),
        findsOneWidget,
      );
      expect(await store.inventory.recentTransferOrders(), isEmpty);
      expect(
        await store.inventory.stockForWarehouse(product.id, source.id),
        12,
      );
    },
  );
}
