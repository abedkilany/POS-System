import 'dart:convert';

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
    'AUD-T01C-M01-W2-SAL003-INVALID missing held-cart product is rejected and retained',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await LocalDatabaseService.setString(
        'sale_held_carts_v1',
        jsonEncode(<Map<String, Object>>[
          <String, Object>{
            'id': 'm01-w2-held-missing-product-cart',
            'name': 'M01 W2 missing product cart',
            'createdAt': '2045-03-13T11:00:00.000Z',
            'items': <Map<String, Object>>[
              <String, Object>{
                'productId': 'm01-w2-missing-held-product',
                'productName': 'M01 W2 missing held product',
                'quantity': 2,
                'saleUnitId': 'base',
                'saleUnit': <String, Object>{
                  'id': 'base',
                  'name': 'Unit',
                  'conversionToBase': 1,
                  'price': 14,
                  'originalPrice': 14,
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
          id: 'm01-w2-held-cart-viewer',
          fullName: 'M01 W2 held cart viewer',
          username: 'm01-w2-held-cart-viewer',
          roleId: 'm01-w2-held-cart-viewer-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 held cart viewer',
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
        home: SalesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final restoreButton = find.text('${tr.text('restore')} (1)');
      expect(restoreButton, findsOneWidget);
      await tester.tap(restoreButton);
      await tester.pumpAndSettle();
      final heldCart = find.text('M01 W2 missing product cart');
      expect(heldCart, findsOneWidget);
      await tester.tap(heldCart);
      await tester.pumpAndSettle();

      expect(find.text(tr.text('held_cart_products_missing')), findsOneWidget);
      expect(find.text('${tr.text('restore')} (1)'), findsOneWidget);
      final stored = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'sale_held_carts_v1' "
        "UNION ALL SELECT value FROM local_key_values "
        "WHERE key = 'sale_held_carts_v1' LIMIT 1",
      ).getSingle();
      expect(stored.read<String>('value'), contains('m01-w2-missing-held-product'));
    },
  );
}
