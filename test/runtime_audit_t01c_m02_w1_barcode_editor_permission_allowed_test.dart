import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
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

Future<void> _applyActor(
  AppStore store, {
  required String id,
  required Set<String> permissions,
}) =>
    store.security.applySessionUser(
      activeUser: AppUser(
        id: id,
        fullName: id,
        username: id,
        passwordHash: '',
        roleId: '$id-role',
      ),
      currentRole: id,
      permissions: permissions,
      rememberLogin: false,
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-BAR-004-P-03 edit permission gates barcode generation and authorized save persists generated value',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w1-bar004-allowed-product',
        code: 'M02-W1-BAR004-ALLOWED',
        name: 'BAR-004 permission product',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(product);
      final database = SqliteMigrationManager.database!;
      final syncBefore = await database.customSelect(
        '''SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'product' AND entity_id = ?''',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      await _applyActor(
        store,
        id: 'm02-w1-bar004-viewer',
        permissions: const <String>{AppPermission.productsView},
      );

      await tester.pumpWidget(_productsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      final editorEntry = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.edit_outlined),
      );
      expect(editorEntry.onPressed, isNull);
      final deniedSyncCount = await database.customSelect(
        '''SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'product' AND entity_id = ?''',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      expect(
        deniedSyncCount.read<int>('n'),
        syncBefore.read<int>('n'),
      );
      final deniedProduct = (await BusinessSqliteStore.readProducts(database))
          .singleWhere((item) => item.id == product.id);
      expect(deniedProduct.barcode, isEmpty);

      await _applyActor(
        store,
        id: 'm02-w1-bar004-editor',
        permissions: const <String>{AppPermission.productsEdit},
      );
      await tester.pumpWidget(_productsPage(store));
      await tester.pumpAndSettle();
      final productCard = find.ancestor(
        of: find.text(product.name),
        matching: find.byType(Card),
      );
      expect(productCard, findsOneWidget);
      final enabledEditor = find.descendant(
        of: productCard,
        matching: find.byIcon(Icons.edit_outlined),
      );
      expect(tester.widget<IconButton>(enabledEditor).onPressed, isNotNull);
      await tester.tap(enabledEditor);
      await tester.pumpAndSettle();
      final generateBarcode = find.widgetWithText(
        OutlinedButton,
        tr.text('generate_barcode'),
      );
      expect(generateBarcode, findsOneWidget);
      await tester.tap(generateBarcode);
      await tester.pumpAndSettle();
      final barcodeField = find.byWidgetPredicate(
        (widget) => widget is TextFormField &&
            widget.decoration?.labelText == tr.text('barcode'),
      );
      final generated =
          tester.widget<TextFormField>(barcodeField).controller!.text;
      expect(generated, matches(RegExp(r'^\d{13}$')));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      final updated = store.catalog.productById(product.id)!;
      expect(updated.barcode, generated);
      final durable = (await BusinessSqliteStore.readProducts(database))
          .singleWhere((item) => item.id == product.id);
      expect(durable.barcode, generated);
      final syncAfter = await database.customSelect(
        '''SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'product' AND entity_id = ?''',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      expect(syncAfter.read<int>('n'), greaterThan(syncBefore.read<int>('n')));
    },
  );
}
