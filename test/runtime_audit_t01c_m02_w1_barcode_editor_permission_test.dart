import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _productsPage(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: ProductsPage(store: store),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-BAR-004-P-01 products viewer cannot enter existing product editor',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-barcode-permission-product',
        code: 'M02-W1-BAR-PERMISSION',
        name: 'M02 barcode permission product',
        stock: 0,
      ));
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-products-viewer',
          fullName: 'Products viewer',
          username: 'm02-w1-products-viewer',
          passwordHash: '',
          roleId: 'm02-w1-products-viewer-role',
        ),
        currentRole: 'm02-w1-products-viewer-role',
        permissions: const <String>{AppPermission.productsView},
        rememberLogin: false,
      );
      await tester.pumpWidget(_productsPage(store));
      await tester.pumpAndSettle();

      final editorEntry = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.edit_outlined),
      );
      expect(editorEntry.onPressed, isNull);
      final addEntry = tester.widget<FilledButton>(
        find.widgetWithText(
          FilledButton,
          AppLocalizations.of(tester.element(find.byType(ProductsPage)))
              .text('add_product'),
        ),
      );
      expect(addEntry.onPressed, isNull);
    },
  );
}
