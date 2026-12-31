import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/inventory_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/widgets/summary_card.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _inventoryHarness(AppStore store, {Key? key}) => MaterialApp(
      key: key,
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: InventoryPage(store: store)),
    );

Future<void> _applyInventoryActor(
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
        roleId: id,
        extraPermissions: permissions,
      ),
      currentRole: id,
      permissions: permissions,
      rememberLogin: false,
    );

Future<void> _openWasteLoss(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(_inventoryHarness(store));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Waste & Loss').last);
  await tester.pumpAndSettle();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witnesses only; execution evidence remains NOT_RUN.
  testWidgets(
    'AUD-T01C-M02-W1-INV-033 empty history and view permission are bounded',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await _applyInventoryActor(
        store,
        id: 'm02-w1-waste-viewer',
        permissions: const <String>{
          AppPermission.inventoryView,
          AppPermission.inventoryWasteView,
        },
      );

      await _openWasteLoss(tester, store);

      expect(find.text('No waste or loss records yet.'), findsOneWidget);
      expect(find.text('Record waste / loss'), findsNothing);
      expect(find.text('Loss records'), findsOneWidget);

      await _applyInventoryActor(
        store,
        id: 'm02-w1-inventory-only-viewer',
        permissions: const <String>{AppPermission.inventoryView},
      );
      await tester.pumpWidget(
        _inventoryHarness(store, key: const ValueKey<String>('no-waste-view')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Waste & Loss').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Waste and loss reporting is not available for your current role.'),
        findsOneWidget,
      );
      expect(find.text('Record waste / loss'), findsNothing);
    },
  );

  testWidgets(
    'AUD-T01C-M02-W1-INV-033 report reads exact persisted waste records',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 't01c-m02-w1-waste-history-product';
      final product = support.phase5Product(
        id: productId,
        code: 'M02-W1-WASTE-HISTORY',
        name: 'M02 W1 waste history product',
        stock: 0,
        cost: 3,
      );
      await store.catalog.addOrUpdateProduct(product);
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W1 waste history depot',
      );
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'M02 W1 waste history opening stock',
      );
      await store.inventory.recordWasteLoss(
        productId: product.id,
        warehouseId: warehouse.id,
        quantity: 2,
        reason: 'M02 W1 waste history fixture',
        adjustmentCategory: 'other',
        notes: 'source-backed report row',
      );

      final database = SqliteMigrationManager.database!;
      final durableRows = await database.customSelect(
        '''
        SELECT product_id, product_name, quantity, warehouse_id,
               adjustment_category, notes
        FROM stock_movements
        WHERE movement_type = 'waste' AND product_id = ?
        ''',
        variables: [Variable<String>(productId)],
      ).get();
      expect(durableRows, hasLength(1));
      expect(durableRows.single.read<String>('product_name'), product.name);
      expect(durableRows.single.read<double>('quantity'), -2);
      expect(durableRows.single.read<String>('warehouse_id'), warehouse.id);
      expect(durableRows.single.read<String>('notes'), 'source-backed report row');

      await _applyInventoryActor(
        store,
        id: 'm02-w1-waste-read-only',
        permissions: const <String>{
          AppPermission.inventoryView,
          AppPermission.inventoryWasteView,
        },
      );
      await _openWasteLoss(tester, store);

      expect(find.text(product.name), findsOneWidget);
      expect(find.text('Loss records'), findsOneWidget);
      final lossCountCard = find.ancestor(
        of: find.text('Loss records'),
        matching: find.byType(SummaryCard),
      );
      expect(find.descendant(of: lossCountCard, matching: find.text('1')),
          findsOneWidget);
      expect(find.textContaining('2.0'), findsOneWidget);
      expect(find.text('Record waste / loss'), findsNothing);
    },
  );
}
