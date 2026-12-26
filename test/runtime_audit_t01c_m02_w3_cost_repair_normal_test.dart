import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/features/maintenance/phase10_health_service.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _maintenanceApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: MaintenancePage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W3-AUX-015-N-01 maintenance UI repairs product cost from positive batch valuation',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-cost-repair-normal-product';
      final product = support.phase5Product(
        id: productId,
        code: 'M02-W3-COST-REPAIR-NORMAL',
        stock: 0,
        cost: 5,
      );
      await store.catalog.addOrUpdateProduct(product);
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 repair source',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 2,
        reason: 'Create authoritative positive batch valuation',
        operationReferenceId: 'm02-w3-cost-repair-seed',
      );
      final db = SqliteMigrationManager.database!;
      final batch = await db.customSelect(
        'SELECT unit_cost FROM inventory_batches WHERE product_id = ? '
        'AND store_id = ? AND status = ?',
        variables: <Variable<Object>>[
          const Variable<String>(productId),
          Variable<String>(store.runtime.identity.storeId),
          const Variable<String>('active'),
        ],
      ).getSingle();
      expect(batch.read<double>('unit_cost'), 5);

      await store.catalog.addOrUpdateProduct(product.copyWith(cost: 0));
      expect(store.catalog.productById(productId)!.cost, 0);
      await tester.pumpWidget(_maintenanceApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(MaintenancePage)),
      );
      await tester.tap(find.text(tr.text('repair_product_costs')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('repair_product_costs_title')), findsOneWidget);
      await tester.tap(find.text(tr.text('repair_product_costs_confirm')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(store.catalog.productById(productId)!.cost, 5);
      final persisted = (await BusinessSqliteStore.readProducts(db))
          .singleWhere((item) => item.id == productId);
      expect(persisted.cost, 5);
      expect(persisted.usdCost, 5);

      // AUD-T01C-M02-W3-INV-024-X-01
      final healthReport = await Phase10HealthService(store).run();
      final inventoryTraceabilityCheck = healthReport.checks.singleWhere(
        (check) => check.id == 'phase10_inventory_traceability',
      );
      expect(inventoryTraceabilityCheck.level, Phase10HealthLevel.healthy);
      expect(inventoryTraceabilityCheck.details['healthy'], isTrue);
      expect(
        (inventoryTraceabilityCheck.details['batchCount'] as num).toInt(),
        greaterThan(0),
      );
      expect(inventoryTraceabilityCheck.details['issueCount'], 0);
    },
  );
}
