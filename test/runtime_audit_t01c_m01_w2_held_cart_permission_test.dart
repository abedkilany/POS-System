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
    'AUD-T01C-M01-W2-SAL003-PERMISSION viewer without sales create cannot restore held cart',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-held-cart-permission-product';
      const productName = 'M01 W2 held cart permission product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-HELD-CART-PERMISSION',
          name: productName,
          stock: 5,
          price: 12,
          cost: 4,
        ),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-held-cart-seller',
          fullName: 'M01 W2 held cart seller',
          username: 'm01-w2-held-cart-seller',
          roleId: 'm01-w2-held-cart-seller-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 held cart seller',
        permissions: const <AppPermission>{
          AppPermission.salesView,
          AppPermission.salesCreate,
        },
        rememberLogin: false,
      );

      Future<void> mountSalesPage() async {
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
      }

      await mountSalesPage();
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
      await tester.tap(find.text(tr.text('hold_cart')).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'M01 W2 Permission Hold');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
      await tester.pumpAndSettle();

      final heldBefore = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'sale_held_carts_v1' "
        "UNION ALL SELECT value FROM local_key_values "
        "WHERE key = 'sale_held_carts_v1' LIMIT 1",
      ).getSingle();
      expect(heldBefore.read<String>('value'), contains(productId));
      expect(heldBefore.read<String>('value'), contains('M01 W2 Permission Hold'));

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-held-cart-viewer',
          fullName: 'M01 W2 held cart viewer',
          username: 'm01-w2-held-cart-viewer',
          roleId: 'm01-w2-held-cart-viewer-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 held cart viewer without sales create',
        permissions: const <AppPermission>{AppPermission.salesView},
        rememberLogin: false,
      );
      await mountSalesPage();
      final restore = find.text('${tr.text('restore')} (1)');
      expect(restore, findsOneWidget);
      final restoreButton = tester.widget<TextButton>(
        find.ancestor(of: restore, matching: find.byType(TextButton)),
      );
      expect(restoreButton.onPressed, isNull);
      final heldAfter = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'sale_held_carts_v1' "
        "UNION ALL SELECT value FROM local_key_values "
        "WHERE key = 'sale_held_carts_v1' LIMIT 1",
      ).getSingle();
      expect(heldAfter.read<String>('value'), contains(productId));
      expect(heldAfter.read<String>('value'), contains('M01 W2 Permission Hold'));
    },
  );
}
