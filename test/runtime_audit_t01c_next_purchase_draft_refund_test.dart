import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _supplierId = 'a02-purchase-retry-supplier';
const _productId = 'a02-purchase-retry-product';

Widget _purchaseHost(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    );

Future<int> _count(String table,
        {String where = '1 = 1', List<Object> variables = const []}) async =>
    (await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS count FROM $table WHERE $where',
      variables: variables.map((value) => Variable<Object>(value)).toList(),
    ).getSingle())
        .read<int>('count');

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-A02-PUR001 mounted draft retries the persisted create intent after a lost UI response',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: _supplierId,
          name: 'A02 retry supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: _productId,
          code: 'A02-PUR-RETRY',
          name: 'A02 purchase retry product',
          stock: 0,
          price: 13,
          cost: 5,
        ),
      );

      await tester.pumpWidget(_purchaseHost(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      await tester.tap(find.text(tr.text('new_purchase')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final supplierField = find.byWidgetPredicate((widget) =>
          widget is DropdownButtonFormField<String> &&
          widget.decoration.labelText == tr.text('supplier'));
      await tester.tap(supplierField.last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('A02 retry supplier').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.tap(find.text(tr.text('search_product')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('A02 purchase retry product').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final quantityField = find.byWidgetPredicate((widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('quantity'));
      final costField = find.byWidgetPredicate((widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('unit_cost'));
      await tester.enterText(quantityField.last, '2');
      await tester.enterText(costField.last, '5');
      await tester.tap(find.text(tr.text('add_product_to_purchase')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TEMP TRIGGER audit_purchase_create_response_loss
        BEFORE DELETE ON settings
        WHEN OLD.key LIKE 'pending_purchase_create_v1_%'
        BEGIN SELECT RAISE(ABORT, 'audit purchase response lost'); END
        ''');
      try {
        await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      } finally {
        await db.customStatement(
            'DROP TRIGGER audit_purchase_create_response_loss');
      }

      final committed = await db.customSelect(
        "SELECT id FROM purchases WHERE supplier_id = ? AND status = 'Draft' AND deleted_at = ''",
        variables: const <Variable<Object>>[
          Variable<String>(_supplierId),
        ],
      ).get();
      expect(committed, hasLength(1));
      final purchaseId = committed.single.read<String>('id');
      final pendingIntent = await db.customSelect(
        "SELECT value FROM settings WHERE key LIKE 'pending_purchase_create_v1_%'",
      ).get();
      expect(pendingIntent, hasLength(1));
      expect(
        await _count('purchase_items',
            where: 'purchase_id = ?', variables: <Object>[purchaseId]),
        1,
      );
      expect(
        await _count('stock_movements',
            where: 'reference_id = ?', variables: <Object>[purchaseId]),
        0,
      );
      expect(
        await db.customSelect(
          "SELECT id FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'create'",
          variables: <Variable<Object>>[Variable<String>(purchaseId)],
        ).get(),
        hasLength(1),
      );

      // The first UI response was lost after commit, so the dialog and its
      // pending request ID remain available for the same user intent.
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        await _count('purchases', where: 'id = ?', variables: <Object>[purchaseId]),
        1,
      );
      expect(
        await _count('purchase_items',
            where: 'purchase_id = ?', variables: <Object>[purchaseId]),
        1,
      );
      expect(
        await _count('stock_movements',
            where: 'reference_id = ?', variables: <Object>[purchaseId]),
        0,
      );
      expect(
        await db.customSelect(
          "SELECT id FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'create'",
          variables: <Variable<Object>>[Variable<String>(purchaseId)],
        ).get(),
        hasLength(1),
      );
      expect(await db.customSelect(
        "SELECT value FROM settings WHERE key LIKE 'pending_purchase_create_v1_%'",
      ).get(), isEmpty);
      expect(await store.inventory.totalStockFromSqlite(_productId), 0);

      // Clearing the recovered intent allows an intentional later draft with
      // the same fields to receive a fresh request identity.
      await tester.tap(find.text(tr.text('new_purchase')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final nextSupplierField = find.byWidgetPredicate((widget) =>
          widget is DropdownButtonFormField<String> &&
          widget.decoration.labelText == tr.text('supplier'));
      await tester.tap(nextSupplierField.last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('A02 retry supplier').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('search_product')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('A02 purchase retry product').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final nextQuantityField = find.byWidgetPredicate((widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('quantity'));
      final nextCostField = find.byWidgetPredicate((widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('unit_cost'));
      await tester.enterText(nextQuantityField.last, '2');
      await tester.enterText(nextCostField.last, '5');
      await tester.tap(find.text(tr.text('add_product_to_purchase')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final allDrafts = await db.customSelect(
        "SELECT id FROM purchases WHERE supplier_id = ? AND status = 'Draft' AND deleted_at = '' ORDER BY id",
        variables: const <Variable<Object>>[
          Variable<String>(_supplierId),
        ],
      ).get();
      expect(allDrafts, hasLength(2));
      expect(allDrafts.map((row) => row.read<String>('id')).toSet(), hasLength(2));
      expect(await _count('stock_movements', where: 'movement_type = ?',
          variables: const <Object>['purchase_receive']), 0);
      expect(await store.inventory.totalStockFromSqlite(_productId), 0);
      expect(tester.takeException(), isNull);
    },
  );
}
