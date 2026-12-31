import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/barcode/barcode_labels_page.dart';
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
    'AUD-T01C-M02-W1-BAR-004-P-02 products viewer cannot generate missing barcode labels',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-barcode-generation-permission-product',
        code: 'M02-W1-BAR-GEN-PERMISSION',
        name: 'M02 barcode generation permission product',
        stock: 0,
      ));
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-barcode-label-viewer',
          fullName: 'Barcode label viewer',
          username: 'm02-w1-barcode-label-viewer',
          passwordHash: '',
          roleId: 'm02-w1-barcode-label-viewer-role',
        ),
        currentRole: 'm02-w1-barcode-label-viewer-role',
        permissions: const <String>{AppPermission.productsView},
        rememberLogin: false,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(body: BarcodeLabelsPage(store: store)),
      ));
      await tester.pumpAndSettle();
      final labels = AppLocalizations.of(
        tester.element(find.byType(BarcodeLabelsPage)),
      );
      final generate = find.widgetWithText(
        OutlinedButton,
        labels.text('generate_missing_barcodes'),
      );
      expect(generate, findsOneWidget);
      expect(tester.widget<OutlinedButton>(generate).onPressed, isNull);

      final product = store.catalog.products.singleWhere(
        (item) => item.id == 'm02-w1-barcode-generation-permission-product',
      );
      expect(product.barcode, isEmpty);
      final durableProduct = (await BusinessSqliteStore.readProducts(
        SqliteMigrationManager.database!,
      )).singleWhere(
        (item) => item.id == 'm02-w1-barcode-generation-permission-product',
      );
      expect(durableProduct.barcode, isEmpty);
    },
  );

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

  testWidgets(
    'AUD-T01C-M02-W1-BAR-005-P-01 authorized editor copies the existing barcode',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support
            .phase5Product(
              id: 'm02-w1-barcode-copy-authorized-product',
              code: 'M02-W1-BAR-COPY-AUTH',
              name: 'M02 authorized barcode copy product',
              stock: 0,
            )
            .copyWith(barcode: '5555555555550'),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-barcode-copy-editor',
          fullName: 'Barcode copy editor',
          username: 'm02-w1-barcode-copy-editor',
          passwordHash: '',
          roleId: 'm02-w1-barcode-copy-editor-role',
        ),
        currentRole: 'Barcode copy editor',
        permissions: const <String>{AppPermission.productsEdit},
        rememberLogin: false,
      );

      final copied = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map<Object?, Object?>)['text'] as String);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ));

      await tester.pumpWidget(_productsPage(store));
      await tester.pumpAndSettle();
      final labels = AppLocalizations.of(
        tester.element(find.byType(ProductsPage)),
      );
      await tester.tap(find.byTooltip(labels.text('edit')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(labels.text('copy_barcode')));
      await tester.pumpAndSettle();

      expect(copied, <String>['5555555555550']);
      expect(find.text(labels.text('barcode_copied')), findsOneWidget);
    },
  );
}
