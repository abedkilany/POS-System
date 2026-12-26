import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/inventory/inventory_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W3-INV-014-N-01 batch count from InventoryPage persists an adjustment',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-batch-count-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W3-BATCH-COUNT',
          name: 'M02 W3 Batch Count Product',
          stock: 0,
          cost: 3,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 batch count warehouse',
        code: 'M02-W3-BCW',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 2,
        reason: 'M02 batch count UI fixture',
        operationReferenceId: 'AUD-T01C-M02-W3-INV014-SEED',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w3-batch-count-manager',
          fullName: 'M02 W3 Batch Count Manager',
          username: 'm02-w3-batch-count-manager',
          passwordHash: '',
          roleId: 'm02-w3-batch-count-manager-role',
          extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
        ),
        currentRole: 'm02-w3-batch-count-manager-role',
        permissions: const <String>{AppPermission.inventoryCorrectionsManage},
        rememberLogin: false,
      );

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
          home: Scaffold(body: InventoryPage(store: store)),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(InventoryPage)));
      await tester.tap(find.text(tr.text('unified_batch')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final productRow = find.ancestor(
        of: find.text('M02 W3 Batch Count Product'),
        matching: find.byType(Card),
      );
      final rowMenu = find.descendant(
        of: productRow,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.tap(rowMenu);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('batch_count')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextField).last, '3');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final db = SqliteMigrationManager.database!;
      final balance = await db.customSelect(
        'SELECT bb.quantity FROM inventory_batch_balances bb '
        'INNER JOIN inventory_batches b ON b.id = bb.batch_id '
        'WHERE b.product_id = ? AND bb.warehouse_id = ?',
        variables: <Variable<Object>>[
          const Variable<String>(productId),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();
      expect(balance.read<double>('quantity'), 3);
      final adjustment = await db.customSelect(
        "SELECT quantity, adjustment_category FROM stock_movements "
        "WHERE product_id = ? AND movement_type = 'count_adjustment' "
        "AND deleted_at = ''",
        variables: const <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(adjustment.read<double>('quantity'), 1);
      expect(adjustment.read<String>('adjustment_category'), 'stock_count_adjustment');
      expect(await store.inventory.totalStockFromSqlite(productId), 3);
    },
  );
}
