import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/manufacturing_page.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _manufacturingHarness(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: ManufacturingPage(store: store),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  testWidgets(
    'AUD-T01C-M02-W1-MFG-013 details show the persisted completed order',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-detail-raw',
        code: 'M02-W1-DETAIL-RAW',
        name: 'M02 W1 detail component',
        stock: 0,
        cost: 6,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-detail-output',
        code: 'M02-W1-DETAIL-OUTPUT',
        name: 'M02 W1 detail output',
        stock: 0,
        cost: 0,
      ));
      final raw = await store.inventory.createWarehouse(
        name: 'M02 W1 raw warehouse',
      );
      final finished = await store.inventory.createWarehouse(
        name: 'M02 W1 finished warehouse',
      );
      await store.inventory.adjustStock(
        productId: 'm02-w1-detail-raw',
        warehouseId: raw.id,
        quantityDelta: 8,
        reason: 'M02 W1 order detail fixture',
      );
      final bom = await store.inventory.createBillOfMaterials(
        name: 'M02 W1 detail recipe',
        outputProductId: 'm02-w1-detail-output',
        outputQuantity: 2,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'm02-w1-detail-raw',
            productName: '',
            quantity: 3,
            unitCost: 0,
          ),
        ],
      );
      final started = await store.inventory.startManufacturingOrder(
        bomId: bom.id,
        quantity: 2,
        rawMaterialsWarehouseId: raw.id,
        finishedGoodsWarehouseId: finished.id,
      );
      final order = await store.inventory.finishManufacturingOrder(
        orderId: started.id,
        actualQuantity: 2,
      );

      final database = SqliteMigrationManager.database!;
      final before = await database.customSelect(
        '''
        SELECT COUNT(*) AS n FROM stock_movements
        WHERE reference_id = ? AND deleted_at = ''
        ''',
        variables: [Variable<String>(order.id)],
      ).getSingle();
      final rawBefore = await store.inventory.stockForWarehouse(
        'm02-w1-detail-raw',
        raw.id,
      );
      final outputBefore = await store.inventory.stockForWarehouse(
        'm02-w1-detail-output',
        finished.id,
      );

      await tester.pumpWidget(_manufacturingHarness(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manufacturing orders'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(order.orderNo));
      await tester.pumpAndSettle();

      expect(find.text('M02 W1 detail recipe'), findsWidgets);
      expect(find.text('M02 W1 detail output'), findsWidgets);
      expect(find.text('M02 W1 raw warehouse'), findsWidgets);
      expect(find.text('M02 W1 finished warehouse'), findsWidgets);
      expect(find.text('M02 W1 detail component'), findsWidgets);
      expect(find.textContaining('3.00'), findsOneWidget);
      expect(
        await store.inventory.stockForWarehouse('m02-w1-detail-raw', raw.id),
        rawBefore,
      );
      expect(
        await store.inventory.stockForWarehouse(
          'm02-w1-detail-output',
          finished.id,
        ),
        outputBefore,
      );
      final after = await database.customSelect(
        '''
        SELECT COUNT(*) AS n FROM stock_movements
        WHERE reference_id = ? AND deleted_at = ''
        ''',
        variables: [Variable<String>(order.id)],
      ).getSingle();
      expect(after.data['n'], before.data['n']);
    },
  );
}
