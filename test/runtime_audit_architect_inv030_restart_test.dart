import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/warehouse_transfer_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _matchingRows(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where', variables: vars,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);
  testWidgets('AUD-T01C-ARCH-INV030 transfer draft is discarded after validated SQLite reopen',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = (await tester.runAsync(() async {
    final store = await support.readyPhase5SqliteStore();
    final product = support.phase5Product(
      id: 'w12-draft-product',
      code: 'W12-DRAFT',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    final source = await store.inventory.createWarehouse(
      name: 'W12 draft source',
      code: 'W12-DS',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1));
    await store.inventory.createWarehouse(
      name: 'W12 draft destination',
      code: 'W12-DD',
    );
    await store.inventory.adjustStock(
      productId: product.id,
      warehouseId: source.id,
      quantityDelta: 5,
      reason: 'independent draft availability fixture',
    );

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-transfer-drafter',
        fullName: 'W12 Transfer Drafter',
        username: 'w12-transfer-drafter',
        passwordHash: '',
        roleId: 'w12-transfer-drafter',
        extraPermissions: <String>{AppPermission.inventoryWarehousesManage},
      ),
      currentRole: 'W12 Transfer Drafter',
      permissions: <String>{AppPermission.inventoryWarehousesManage},
      rememberLogin: false,
    );
    return (store: store, product: product, source: source);
    }))!;
    final store = fixture.store;
    final product = fixture.product;
    final source = fixture.source;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: WarehouseTransferPage(store: store)),
    ));
    await tester.pumpAndSettle();
    final from = find.byWidgetPredicate((widget) =>
        widget is DropdownButtonFormField<String> &&
        widget.key.toString().contains('from-warehouse'));
    expect(from, findsOneWidget);
    if (tester.widget<DropdownButtonFormField<String>>(from).initialValue != source.id) {
      await tester.tap(from);
      await tester.pumpAndSettle();
      await tester.tap(find.text('W12 draft source').last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text(product.name));
    await tester.pumpAndSettle();
    expect(find.text(product.name), findsWidgets);
    expect(find.textContaining('(1)'), findsOneWidget);
    expect(find.text('Total: 1'), findsOneWidget);
    await tester.enterText(find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == AppLocalizations.of(tester.element(find.byType(WarehouseTransferPage))).text('qty')), '2');
    await tester.pumpAndSettle();
    expect(find.text('Total: 2'), findsOneWidget);

    final identityBefore = store.runtime.identity.toJson();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final restarted = (await tester.runAsync(() async {
    await support.shutdownPhase5SqliteStoreForTesting();
    final reopenResult =
        await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    final reopenedDatabase = SqliteMigrationManager.database;
    if (!reopenResult.sqliteFoundationReady || reopenedDatabase == null) {
      throw StateError('The W12 transfer draft SQLite file did not reopen.');
    }
    await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
    await LocalDatabaseService.initialize();
    final restarted = AppStore();
    addTearDown(() async {
      await restarted.runtime.prepareForShutdown();
      restarted.dispose();
      await LocalDatabaseService.resetForTesting();
    });
    await restarted.runtime.initialize(hydrateHeavyData: false);
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(restarted.runtime.identity.toJson(), identityBefore);
    await restarted.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w12-transfer-restarted',
        fullName: 'W12 Transfer Restarted',
        username: 'w12-transfer-restarted',
        passwordHash: '',
        roleId: 'w12-transfer-restarted',
        extraPermissions: <String>{AppPermission.inventoryWarehousesManage},
      ),
      currentRole: 'W12 Transfer Restarted',
      permissions: <String>{AppPermission.inventoryWarehousesManage},
      rememberLogin: false,
    );
    return restarted;
    }))!;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: WarehouseTransferPage(store: restarted)),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('(0)'), findsOneWidget);
    expect(find.text('Total: 0'), findsOneWidget);
    await tester.runAsync(() async {
      expect(await _matchingRows(
        'warehouse_transfer_orders',
        "deleted_at = ''",
        const <Variable<Object>>[],
      ), 0);
      expect(await _matchingRows(
        'pending_sync_changes',
        "entity_type = 'warehouse_transfer_order'",
        const <Variable<Object>>[],
      ), 0);
      expect(await _matchingRows(
        'sync_events',
        "entity_type = 'warehouse_transfer_order'",
        const <Variable<Object>>[],
      ), 0);
      expect(await _matchingRows(
        'stock_movements',
        "movement_type IN ('transfer_out', 'transfer_in') AND deleted_at = ''",
        const <Variable<Object>>[],
      ), 0);
      expect(await support.sqliteWarehouseQuantity(
        productId: product.id,
        warehouseId: source.id,
        storeId: restarted.runtime.identity.storeId,
      ), 5);
    });
  });
}
