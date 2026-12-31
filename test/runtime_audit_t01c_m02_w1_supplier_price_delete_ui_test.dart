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

Widget _localizedProductsPage(AppStore store) => MaterialApp(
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
    'AUD-T01C-M02-W1-PRD-021-N-01 product editor removal persists supplier price deletion',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w1-prd021-product';
      const removedPriceId = 'm02-w1-prd021-removed-price';
      const retainedPriceId = 'm02-w1-prd021-retained-price';
      const removedSupplierId = 'm02-w1-prd021-supplier-a';
      const retainedSupplierId = 'm02-w1-prd021-supplier-b';
      final product = support.phase5Product(
        id: productId,
        code: 'M02-W1-PRD021',
        name: 'PRD-021 supplier price UI product',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(product);
      await store.commerce.addOrUpdateSupplier(Supplier(
        id: removedSupplierId,
        name: 'PRD-021 Supplier A',
        phone: '',
        address: '',
        notes: '',
      ));
      await store.commerce.addOrUpdateSupplier(Supplier(
        id: retainedSupplierId,
        name: 'PRD-021 Supplier B',
        phone: '',
        address: '',
        notes: '',
      ));
      await store.commerce.addOrUpdateSupplierProductPrice(
        SupplierProductPrice(
          id: removedPriceId,
          productId: productId,
          supplierId: removedSupplierId,
          cost: 4.25,
          isPreferred: true,
        ),
      );
      await store.commerce.addOrUpdateSupplierProductPrice(
        SupplierProductPrice(
          id: retainedPriceId,
          productId: productId,
          supplierId: retainedSupplierId,
          cost: 5.5,
        ),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-prd021-editor',
          fullName: 'PRD-021 editor',
          username: 'm02-w1-prd021-editor',
          passwordHash: '',
          roleId: 'm02-w1-prd021-editor-role',
        ),
        currentRole: 'PRD-021 editor',
        permissions: const <String>{AppPermission.productsEdit},
        rememberLogin: false,
      );

      await tester.pumpWidget(_localizedProductsPage(store));
      await tester.pumpAndSettle();
      expect(find.text(product.name), findsOneWidget);
      await tester.tap(find.widgetWithIcon(IconButton, Icons.edit_outlined).first);
      await tester.pumpAndSettle();

      final supplierCard = find.ancestor(
        of: find.text('PRD-021 Supplier A'),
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
      expect(find.text('PRD-021 Supplier A'), findsNothing);
      expect(find.text('PRD-021 Supplier B'), findsOneWidget);

      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      final save = find.widgetWithText(FilledButton, tr.text('save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(
        store.commerce.supplierProductPriceFor(
          productId: productId,
          supplierId: removedSupplierId,
        ),
        isNull,
      );
      expect(
        store.commerce.supplierProductPriceFor(
          productId: productId,
          supplierId: retainedSupplierId,
        )?.cost,
        5.5,
      );

      final db = SqliteMigrationManager.database!;
      final removed = await db.customSelect(
        '''SELECT deleted_at, sync_status
           FROM supplier_product_prices WHERE id = ?''',
        variables: const <Variable<Object>>[
          Variable<String>(removedPriceId),
        ],
      ).getSingle();
      final retained = await db.customSelect(
        '''SELECT deleted_at, cost
           FROM supplier_product_prices WHERE id = ?''',
        variables: const <Variable<Object>>[
          Variable<String>(retainedPriceId),
        ],
      ).getSingle();
      expect(removed.read<String>('deleted_at'), isNotEmpty);
      expect(removed.read<String>('sync_status'), 'pending');
      expect(retained.read<String>('deleted_at'), isEmpty);
      expect(retained.read<double>('cost'), 5.5);

      final deleteEvents = await db.customSelect(
        '''SELECT operation, payload_json
           FROM sync_events
           WHERE entity_type = 'supplier_product_price' AND entity_id = ?
           ORDER BY sequence''',
        variables: const <Variable<Object>>[
          Variable<String>(removedPriceId),
        ],
      ).get();
      expect(deleteEvents, hasLength(2));
      expect(
        deleteEvents.map((row) => row.read<String>('operation')).toList(),
        <String>['create', 'delete'],
      );
      final deletedPayload = jsonDecode(
        deleteEvents.last.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect(deletedPayload['deletedAt'], isNotNull);
      expect(deletedPayload['syncStatus'], 'pending');
    },
  );
}
