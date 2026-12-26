import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-SAL003-PERMISSION-BYPASS salesView actor restores held cart through F5',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-held-cart-shortcut-product';
      const productName = 'M01 W2 held cart shortcut product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-HELD-CART-SHORTCUT',
          name: productName,
          stock: 5,
          price: 12,
          cost: 4,
        ),
      );
      await LocalDatabaseService.setString(
        'sale_held_carts_v1',
        jsonEncode(<Map<String, Object>>[
          <String, Object>{
            'id': 'm01-w2-held-shortcut',
            'name': 'M01 W2 Shortcut Hold',
            'createdAt': '2045-03-10T09:00:00.000Z',
            'items': <Map<String, Object>>[
              <String, Object>{
                'productId': productId,
                'productName': productName,
                'quantity': 1,
                'saleUnitId': 'base',
                'saleUnit': <String, Object>{
                  'id': 'base',
                  'name': '',
                  'conversionToBase': 1,
                  'price': 12,
                  'originalPrice': 12,
                  'originalCurrency': 'USD',
                  'barcode': '',
                  'isDefault': true,
                },
              },
            ],
          },
        ]),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-held-cart-shortcut-viewer',
          fullName: 'M01 W2 held cart shortcut viewer',
          username: 'm01-w2-held-cart-shortcut-viewer',
          roleId: 'm01-w2-held-cart-shortcut-viewer-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 held cart shortcut viewer without sales create',
        permissions: const <AppPermission>{AppPermission.salesView},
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
      final restore = find.text('${tr.text('restore')} (1)');
      expect(restore, findsOneWidget);
      expect(
        tester.widget<TextButton>(
          find.ancestor(of: restore, matching: find.byType(TextButton)),
        ).onPressed,
        isNull,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pumpAndSettle();
      final heldCart = find.text('M01 W2 Shortcut Hold');
      expect(heldCart, findsOneWidget);
      await tester.tap(heldCart);
      await tester.pumpAndSettle();

      final restoredQuantity = find.byWidgetPredicate((widget) {
        if (widget is! TextFormField || widget.key is! ValueKey<String>) {
          return false;
        }
        final key = (widget.key as ValueKey<String>).value;
        return key.startsWith('cart_quantity_${productId}_') &&
            key.endsWith('_1');
      });
      expect(restoredQuantity, findsOneWidget);
      final persisted = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'sale_held_carts_v1' "
        "UNION ALL SELECT value FROM local_key_values "
        "WHERE key = 'sale_held_carts_v1' LIMIT 1",
      ).getSingle();
      expect(persisted.read<String>('value'), '[]');
    },
  );
}
