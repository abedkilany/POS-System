import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W3-INV-002-C-01 concurrent sale warehouse setting reaches SalesPage sale',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-sales-warehouse-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W3-SALE-WH',
          name: 'M02 W3 Sales Warehouse Product',
          stock: 0,
          price: 10,
        ),
      );
      final firstWarehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 sales warehouse A',
        code: 'M02-W3-SWA',
      );
      final secondWarehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 sales warehouse B',
        code: 'M02-W3-SWB',
      );
      for (final entry in <(String, String)>[
        (firstWarehouse.id, 'm02-w3-sale-stock-a'),
        (secondWarehouse.id, 'm02-w3-sale-stock-b'),
      ]) {
        await store.inventory.adjustStock(
          productId: productId,
          warehouseId: entry.$1,
          quantityDelta: 5,
          reason: 'M02 sale warehouse consumer fixture',
          operationReferenceId: entry.$2,
        );
      }

      // AUD-T01C-M02-W3-INV-002-C-01: overlap writes, then bind the winner.
      await Future.wait<void>(<Future<void>>[
        store.inventory.setSaleWarehouseId(firstWarehouse.id),
        store.inventory.setSaleWarehouseId(secondWarehouse.id),
      ]);
      final selectedWarehouseId = store.inventory.saleWarehouseId;
      expect(
        <String>{firstWarehouse.id, secondWarehouse.id},
        contains(selectedWarehouseId),
      );
      final settingKey =
          'sale_warehouse_v1_${store.runtime.identity.storeId}_'
          '${store.runtime.identity.branchId.trim()}';
      final persistedSetting = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(settingKey)],
      ).getSingle();
      expect(persistedSetting.read<String>('value'), selectedWarehouseId);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: Scaffold(body: SalesPage(store: store)),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.text('M02 W3 Sales Warehouse Product').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('continue_payment')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('SalesConfirmPaymentButton')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final db = SqliteMigrationManager.database!;
      final sales = await db.customSelect(
        'SELECT s.id, s.warehouse_id, si.quantity '
        'FROM sales s INNER JOIN sale_items si ON si.sale_id = s.id '
        'WHERE si.product_id = ?',
        variables: const <Variable<Object>>[Variable<String>(productId)],
      ).get();
      expect(sales, hasLength(1));
      expect(sales.single.read<String>('warehouse_id'), selectedWarehouseId);
      expect(sales.single.read<double>('quantity'), 1);
      final movement = await db.customSelect(
        "SELECT warehouse_id, quantity FROM stock_movements "
        "WHERE reference_id = ? AND movement_type = 'sale' AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>(sales.single.read<String>('id')),
        ],
      ).getSingle();
      expect(movement.read<String>('warehouse_id'), selectedWarehouseId);
      expect(movement.read<double>('quantity'), -1);
    },
  );
}
