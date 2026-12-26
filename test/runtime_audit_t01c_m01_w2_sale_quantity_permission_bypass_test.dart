import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-SAL016-PERMISSION-BYPASS salesView actor can increase sale cart quantity without salesCreate',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-sale-quantity-permission-product';
      const productName = 'M01 W2 sale quantity permission product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-SALE-QUANTITY-PERMISSION',
          name: productName,
          stock: 5,
          price: 10,
          cost: 4,
        ),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-sale-quantity-authorized',
          fullName: 'M01 W2 sale quantity authorized seller',
          username: 'm01-w2-sale-quantity-authorized',
          roleId: 'm01-w2-sale-quantity-authorized-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 sale quantity seller',
        permissions: const <AppPermission>{
          AppPermission.salesView,
          AppPermission.salesCreate,
        },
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
        home: SalesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.byTooltip(tr.text('search_product')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final product = find.byWidgetPredicate(
        (widget) =>
            widget is ListTile &&
            widget.title is Text &&
            ((widget.title as Text).data ?? '').startsWith('$productName —'),
      );
      await tester.tap(product);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-sale-quantity-viewer',
          fullName: 'M01 W2 sale quantity viewer',
          username: 'm01-w2-sale-quantity-viewer',
          roleId: 'm01-w2-sale-quantity-viewer-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 sale quantity viewer without salesCreate',
        permissions: const <AppPermission>{AppPermission.salesView},
        rememberLogin: false,
      );
      await tester.pumpAndSettle();
      expect(store.security.canViewSales, isTrue);
      expect(store.security.canSell, isFalse);
      final increase = find.byTooltip(tr.text('increase_qty'));
      expect(increase, findsOneWidget);
      expect(tester.widget<IconButton>(increase).onPressed, isNotNull);
      await tester.tap(increase);
      await tester.pumpAndSettle();

      final quantity = find.byWidgetPredicate((widget) {
        if (widget is! TextFormField || widget.key is! ValueKey<String>) {
          return false;
        }
        final key = (widget.key as ValueKey<String>).value;
        return key.startsWith('cart_quantity_${productId}_') &&
            key.endsWith('_2');
      });
      expect(quantity, findsOneWidget);
      expect(tester.widget<TextFormField>(quantity).initialValue, '2');
      final persistedSaleCount = await SqliteMigrationManager.database!
          .customSelect('SELECT COUNT(*) AS count FROM sales').getSingle();
      expect(persistedSaleCount.read<int>('count'), 0);
    },
  );
}
