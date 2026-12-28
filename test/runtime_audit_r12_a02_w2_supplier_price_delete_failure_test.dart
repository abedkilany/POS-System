import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';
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
    'AUD-T01C-R12-A02-W2-PRD021-FA-01 failed UI removal leaves cache tombstone and durable active row',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      const productId = 'r12-prd021-product';
      const priceId = 'r12-prd021-price';
      const supplierId = 'r12-prd021-supplier';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'R12-PRD021',
        name: 'R12 PRD021 product',
        stock: 0,
      ));
      await store.commerce.addOrUpdateSupplier(Supplier(
        id: supplierId,
        name: 'R12 PRD021 Supplier',
        phone: '',
        address: '',
        notes: '',
      ));
      await store.commerce.addOrUpdateSupplierProductPrice(
        SupplierProductPrice(
          id: priceId,
          productId: productId,
          supplierId: supplierId,
          cost: 4.25,
          isPreferred: true,
        ),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r12-prd021-editor',
          fullName: 'R12 PRD021 editor',
          username: 'r12-prd021-editor',
          passwordHash: '',
          roleId: 'r12-prd021-editor-role',
        ),
        currentRole: 'R12 PRD021 editor',
        permissions: const <String>{
          AppPermission.productsEdit,
          AppPermission.suppliersManage,
        },
        rememberLogin: false,
      );
      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TEMP TRIGGER r12_prd021_price_delete_failure
        BEFORE INSERT ON supplier_product_prices
        WHEN NEW.id = '$priceId' AND NEW.deleted_at <> ''
        BEGIN SELECT RAISE(ABORT, 'R12 injected supplier price delete failure'); END
        ''');

      await tester.pumpWidget(_productsPage(store));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithIcon(IconButton, Icons.edit_outlined).first);
      await tester.pumpAndSettle();
      final supplierCard = find.ancestor(
        of: find.text('R12 PRD021 Supplier'),
        matching: find.byType(Card),
      );
      expect(supplierCard, findsOneWidget);
      await tester.ensureVisible(supplierCard);
      await tester.tap(
        find.descendant(
          of: supplierCard,
          matching: find.byIcon(Icons.delete_outline),
        ),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      final save = find.widgetWithText(FilledButton, tr.text('save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(find.textContaining('R12 injected supplier price delete failure'), findsOneWidget);
      expect(
        store.commerce.supplierProductPriceFor(
          productId: productId,
          supplierId: supplierId,
        ),
        isNull,
      );
      final durable = await db.customSelect(
        'SELECT deleted_at, cost FROM supplier_product_prices WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).getSingle();
      expect(durable.read<String>('deleted_at'), isEmpty);
      expect(durable.read<double>('cost'), 4.25);
      final events = await db.customSelect(
        '''SELECT operation, payload_json FROM sync_events
           WHERE entity_type = 'supplier_product_price' AND entity_id = ?
           ORDER BY sequence''',
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).get();
      expect(events, hasLength(2));
      expect(events.last.read<String>('operation'), 'delete');
      final payload =
          jsonDecode(events.last.read<String>('payload_json')) as Map<String, dynamic>;
      expect(payload['deletedAt'], isNotNull);

      await db.customStatement('DROP TRIGGER r12_prd021_price_delete_failure');
    },
  );
}
