import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-SAL003 restore held cart restores catalog product quantity and total',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const actorId = 'm01-w2-held-cart-seller';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 held cart seller',
          username: actorId,
          roleId: 'm01-w2-held-cart-seller-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 held cart seller',
        permissions: const <AppPermission>{AppPermission.salesView, AppPermission.salesCreate},
        rememberLogin: false,
      );
      const productId = 'm01-w2-held-cart-product';
      const productName = 'M01 W2 held cart product';
      const unitPrice = 12.0;
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-HELD-CART',
          name: productName,
          stock: 6,
          price: unitPrice,
          cost: 4,
        ),
      );
      final catalogRow = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, name, price FROM products WHERE id = ?',
        variables: const [Variable<String>(productId)],
      ).getSingle();
      expect(catalogRow.read<String>('id'), productId);
      expect(catalogRow.read<String>('name'), productName);
      expect((catalogRow.read<num>('price')).toDouble(), unitPrice);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: SalesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.byTooltip(tr.text('search_product')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final result = find.byWidgetPredicate(
        (widget) =>
            widget is ListTile &&
            widget.title is Text &&
            ((widget.title as Text).data ?? '').startsWith('$productName —'),
      );
      expect(result, findsOneWidget);
      await tester.tap(result);
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();
      final holdCart = find.text(tr.text('hold_cart')).last;
      expect(holdCart, findsOneWidget);
      await tester.tap(holdCart);
      await tester.pumpAndSettle();
      final nameField = find.byType(TextField).last;
      await tester.enterText(nameField, 'M01 W2 Restore Witness');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
      await tester.pumpAndSettle();

      final heldSnapshot = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'sale_held_carts_v1' "
        "UNION ALL SELECT value FROM local_key_values "
        "WHERE key = 'sale_held_carts_v1' LIMIT 1",
      ).getSingle();
      expect(heldSnapshot.read<String>('value'), contains(productId));
      expect(heldSnapshot.read<String>('value'), contains('M01 W2 Restore Witness'));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await support.shutdownPhase5SqliteStoreForTesting();
      final foundation =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(foundation.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      await LocalDatabaseService.initialize();
      final reopened = AppStore();
      addTearDown(() async {
        await reopened.runtime.prepareForShutdown();
        reopened.dispose();
      });
      await reopened.runtime.initialize();
      await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);
      await reopened.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 held cart seller',
          username: actorId,
          roleId: 'm01-w2-held-cart-seller-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 held cart seller',
        permissions: const <AppPermission>{AppPermission.salesView, AppPermission.salesCreate},
        rememberLogin: false,
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: SalesPage(store: reopened),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final restoreButton = find.text('${tr.text('restore')} (1)');
      expect(restoreButton, findsOneWidget);
      await tester.tap(restoreButton);
      await tester.pumpAndSettle();
      final heldCart = find.text('M01 W2 Restore Witness');
      expect(heldCart, findsOneWidget);
      await tester.tap(heldCart);
      await tester.pumpAndSettle();

      final quantityField = find.byWidgetPredicate((widget) {
        if (widget is! TextFormField || widget.key is! ValueKey<String>) {
          return false;
        }
        final key = (widget.key as ValueKey<String>).value;
        return key.startsWith('cart_quantity_${productId}_') && key.endsWith('_1');
      });
      expect(quantityField, findsOneWidget);
      expect(tester.widget<TextFormField>(quantityField).initialValue, '1');
      expect(find.text('\$${unitPrice.toStringAsFixed(2)}'), findsNWidgets(2));
      final saved = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT value FROM settings WHERE key = 'sale_held_carts_v1'
        UNION ALL
        SELECT value FROM local_key_values WHERE key = 'sale_held_carts_v1'
        LIMIT 1
        ''',
      ).getSingle();
      expect(saved.read<String>('value'), '[]');
    },
  );
}
