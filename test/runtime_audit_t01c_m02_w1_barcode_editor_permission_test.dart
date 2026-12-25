import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

void main() {
  testWidgets(
    'AUD-T01C-M02-W1-BAR-004-P-01 view-only actor cannot enter product barcode editor',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-barcode-view-only',
        code: 'AUD-BARCODE-VIEW-ONLY',
        stock: 0,
      ));
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'audit-barcode-viewer',
          fullName: 'Audit Barcode Viewer',
          username: 'audit-barcode-viewer',
          passwordHash: '',
          roleId: 'audit-barcode-viewer-role',
        ),
        currentRole: 'Audit Barcode Viewer',
        permissions: const <String>{AppPermission.productsView},
        rememberLogin: false,
      );
      final productIdsBefore = store.catalog.products.map((item) => item.id).toSet();

      await tester.pumpWidget(_wrap(ProductsPage(store: store)));
      await tester.pumpAndSettle();

      expect(store.security.canViewProducts, isTrue);
      expect(store.security.canManageProducts, isFalse);
      final addProductButton =
          find.widgetWithIcon(FilledButton, Icons.add);
      expect(addProductButton, findsOneWidget);
      expect(tester.widget<FilledButton>(addProductButton).onPressed, isNull);
      expect(store.catalog.products.map((item) => item.id).toSet(), productIdsBefore);
    },
  );
}
