import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapPurchasesPage(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: child,
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'Purchases dialog edits an existing draft line and saves the new total',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final setup = await tester.runAsync(() async {
        final store = await support.readyPhase5SqliteStore();
        const productId = 'm01-w1-purchase-draft-ui-product';
        await store.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: productId,
            code: 'M01-W1-DRAFT-UI',
            name: 'M01 W1 UI draft product',
            stock: 0,
            price: 9,
            cost: 4,
          ),
        );
        await store.commerce.addOrUpdateSupplier(
          const Supplier(
            id: 'm01-w1-purchase-draft-ui-supplier',
            name: 'M01 W1 UI draft supplier',
            phone: '555-0119',
            address: 'Audit address',
            notes: '',
          ),
        );
        final draft = await store.commerce.createPurchase(
          supplierId: 'm01-w1-purchase-draft-ui-supplier',
          supplierName: 'M01 W1 UI draft supplier',
          receiveNow: false,
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: productId,
              productName: 'M01 W1 UI draft product',
              quantity: 2,
              unitCost: 4,
            ),
          ],
        );
        return (store: store, draft: draft);
      });
      expect(setup, isNotNull);
      final result = setup!;
      final store = result.store;
      final originalDatabase = SqliteMigrationManager.database!;
      final draft = result.draft;
      expect(draft.isDraft, isTrue);
      expect(draft.subtotal, 8);

      await tester.pumpWidget(_wrapPurchasesPage(PurchasesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      await tester.tap(find.text(draft.purchaseNo).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final editPurchase = find.widgetWithText(
        FilledButton,
        tr.text('edit_purchase'),
      );
      expect(editPurchase, findsOneWidget);
      await tester.tap(editPurchase);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final editLine = find.byTooltip(tr.text('edit'));
      expect(editLine, findsOneWidget);
      await tester.tap(editLine);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final quantity = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('quantity'),
      ).last;
      final unitCost = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('unit_cost'),
      ).last;
      Future<List<Map<String, Object?>>> purchaseSyncSnapshot() async =>
          (await SqliteMigrationManager.database!.customSelect(
            'SELECT operation, payload_json FROM sync_events '
            "WHERE entity_type = 'purchase' AND entity_id = ? ORDER BY rowid",
            variables: <Variable<Object>>[Variable<String>(draft.id)],
          ).get())
              .map((row) => Map<String, Object?>.from(row.data))
              .toList();
      final syncBeforeInvalidAttempt = await purchaseSyncSnapshot();
      await tester.enterText(quantity, '0');
      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('edit_purchase_line')), findsOneWidget);
      final unchangedAfterInvalid = store.commerce.purchases.singleWhere(
        (purchase) => purchase.id == draft.id,
      );
      expect(unchangedAfterInvalid.version, draft.version);
      expect(unchangedAfterInvalid.subtotal, 8);
      expect(unchangedAfterInvalid.items, hasLength(1));
      expect(unchangedAfterInvalid.items.single.productId, productId);
      expect(unchangedAfterInvalid.items.single.quantity, 2);
      expect(unchangedAfterInvalid.items.single.unitCost, 4);
      final invalidAttempt = await SqliteMigrationManager.database!.customSelect(
        'SELECT version FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).getSingle();
      expect(invalidAttempt.read<int>('version'), draft.version);
      final invalidLines = await SqliteMigrationManager.database!.customSelect(
        'SELECT product_id, quantity, unit_cost FROM purchase_items '
        'WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).get();
      expect(invalidLines, hasLength(1));
      expect(invalidLines.single.read<String>('product_id'), productId);
      expect(invalidLines.single.read<double>('quantity'), 2);
      expect(invalidLines.single.read<double>('unit_cost'), 4);
      expect(await purchaseSyncSnapshot(), syncBeforeInvalidAttempt);
      await tester.enterText(quantity, '3');
      await tester.enterText(unitCost, '7');
      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text(tr.text('edit_purchase_line')), findsNothing);
      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final saved = store.commerce.purchases.singleWhere(
        (purchase) => purchase.id == draft.id,
      );
      expect(saved.isDraft, isTrue);
      expect(saved.version, draft.version + 1);
      expect(saved.items, hasLength(1));
      expect(saved.items.single.productId, 'm01-w1-purchase-draft-ui-product');
      expect(saved.items.single.quantity, 3);
      expect(saved.items.single.unitCost, 7);
      expect(saved.subtotal, 21);

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT status, version, sync_status FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).get();
      expect(persisted, hasLength(1));
      expect(persisted.single.read<String>('status'), 'Draft');
      expect(persisted.single.read<int>('version'), draft.version + 1);
      expect(persisted.single.read<String>('sync_status'), 'pending');
      final persistedLines = await SqliteMigrationManager.database!.customSelect(
        'SELECT product_id, quantity, unit_cost FROM purchase_items '
        'WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).get();
      expect(persistedLines, hasLength(1));
      expect(
        persistedLines.single.read<String>('product_id'),
        'm01-w1-purchase-draft-ui-product',
      );
      expect(persistedLines.single.read<double>('quantity'), 3);
      expect(persistedLines.single.read<double>('unit_cost'), 7);

      await tester.tap(find.text(draft.purchaseNo).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(editPurchase);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(editLine);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final revertQuantity = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('quantity'),
      ).last;
      final revertUnitCost = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('unit_cost'),
      ).last;
      await tester.enterText(revertQuantity, '2');
      await tester.enterText(revertUnitCost, '4');
      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final reverted = store.commerce.purchases.singleWhere(
        (purchase) => purchase.id == draft.id,
      );
      expect(reverted.version, draft.version + 2);
      expect(reverted.items.single.quantity, 2);
      expect(reverted.items.single.unitCost, 4);
      expect(reverted.subtotal, 8);
      expect(
        store.catalog.productById('m01-w1-purchase-draft-ui-product')!.stock,
        0,
      );
      final stockMovementCount =
          await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS row_count FROM stock_movements',
      ).getSingle();
      expect(stockMovementCount.read<int>('row_count'), 0);
      final revertedLine = await SqliteMigrationManager.database!.customSelect(
        'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).getSingle();
      expect(revertedLine.read<double>('quantity'), 2);
      expect(revertedLine.read<double>('unit_cost'), 4);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedStore = await tester.runAsync(() async {
        await support.shutdownPhase5SqliteStoreForTesting();
        final foundation =
            await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
        expect(foundation.sqliteFoundationReady, isTrue);
        final reopenedDatabase = SqliteMigrationManager.database!;
        expect(identical(reopenedDatabase, originalDatabase), isFalse);
        await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
        await LocalDatabaseService.initialize();
        final reopened = AppStore();
        addTearDown(() async {
          await reopened.runtime.prepareForShutdown();
          reopened.dispose();
        });
        await reopened.runtime.initialize();
        await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);
        return reopened;
      });
      final afterRestart = reopenedStore!.commerce.purchases.singleWhere(
        (purchase) => purchase.id == draft.id,
      );
      expect(afterRestart.isDraft, isTrue);
      expect(afterRestart.version, draft.version + 2);
      expect(afterRestart.items, hasLength(1));
      expect(afterRestart.items.single.quantity, 2);
      expect(afterRestart.items.single.unitCost, 4);
      expect(afterRestart.subtotal, 8);
      expect(
        reopenedStore.catalog
            .productById('m01-w1-purchase-draft-ui-product')!
            .stock,
        0,
      );
      final restartedStockMovementCount =
          await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS row_count FROM stock_movements',
      ).getSingle();
      expect(restartedStockMovementCount.read<int>('row_count'), 0);
      final restartedLine = await SqliteMigrationManager.database!.customSelect(
        'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).getSingle();
      expect(restartedLine.read<double>('quantity'), 2);
      expect(restartedLine.read<double>('unit_cost'), 4);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'view-only actor cannot launch the purchase duplicate dialog',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        const productId = 'm01-w1-purchase-permission-product';
        await ready.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: productId,
            code: 'M01-W1-PUR-PERMISSION',
            name: 'M01 W1 purchase permission product',
            stock: 0,
            price: 9,
            cost: 4,
          ),
        );
        await ready.commerce.addOrUpdateSupplier(
          const Supplier(
            id: 'm01-w1-purchase-permission-supplier',
            name: 'M01 W1 purchase permission supplier',
            phone: '555-0122',
            address: 'Audit address',
            notes: '',
          ),
        );
        final draft = await ready.commerce.createPurchase(
          supplierId: 'm01-w1-purchase-permission-supplier',
          supplierName: 'M01 W1 purchase permission supplier',
          receiveNow: false,
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: productId,
              productName: 'M01 W1 purchase permission product',
              quantity: 1,
              unitCost: 4,
            ),
          ],
        );
        const grants = <String>{AppPermission.purchasesView};
        await ready.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w1-purchase-viewer',
            fullName: 'M01 W1 purchase viewer',
            username: 'm01-w1-purchase-viewer',
            roleId: 'm01-w1-purchase-viewer-role',
            passwordHash: '',
            extraPermissions: grants,
          ),
          currentRole: 'M01 W1 purchase viewer',
          permissions: grants,
          rememberLogin: false,
        );
        return (store: ready, draft: draft);
      }))!;
      await tester.pumpWidget(
        _wrapPurchasesPage(PurchasesPage(store: store.store)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      await tester.tap(find.text(store.draft.purchaseNo).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.widgetWithText(FilledButton, tr.text('edit_purchase')),
        findsNothing,
      );
      final duplicate = find.widgetWithText(
        OutlinedButton,
        tr.text('duplicate_purchase'),
      );
      expect(duplicate, findsOneWidget);
      await tester.tap(duplicate);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('new_purchase')), findsNothing);
      final purchaseCount = await tester.runAsync(() async {
        return SqliteMigrationManager.database!.customSelect(
          'SELECT COUNT(*) AS row_count FROM purchases',
        ).getSingle();
      });
      expect(purchaseCount, isNotNull);
      expect(purchaseCount!.read<int>('row_count'), 1);
      expect(tester.takeException(), isNull);
    },
  );
}
