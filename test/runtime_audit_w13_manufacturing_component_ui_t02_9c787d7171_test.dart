// T02 targeted integration: fbf14364441bca86070dcf17fc31601e30472a6b
// Original witness: test/runtime_audit_w13_manufacturing_component_ui_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/inventory/manufacturing_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: child,
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-W13-MFG-014-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-015-INVALID_BOUNDARY

  testWidgets(
      'AUD-T01C-W13-MFG-015-N-01 deleting a saved recipe component persists the remaining BOM lines',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    for (final product in <(String, String, String)>[
      ('w13-delete-fg', 'W13-DELETE-FG', 'W13 Delete Finished'),
      ('w13-delete-raw-a', 'W13-DELETE-RAW-A', 'W13 Delete Raw A'),
      ('w13-delete-raw-b', 'W13-DELETE-RAW-B', 'W13 Delete Raw B'),
    ]) {
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: product.$1,
        code: product.$2,
        name: product.$3,
        stock: 0,
        cost: 2,
      ));
    }
    final bom = await store.inventory.createBillOfMaterials(
      name: 'W13 persisted delete recipe',
      outputProductId: 'w13-delete-fg',
      outputQuantity: 1,
      components: const <BillOfMaterialsLine>[
        BillOfMaterialsLine(
          productId: 'w13-delete-raw-a',
          productName: 'W13 Delete Raw A',
          quantity: 2,
          unitCost: 2,
        ),
        BillOfMaterialsLine(
          productId: 'w13-delete-raw-b',
          productName: 'W13 Delete Raw B',
          quantity: 5,
          unitCost: 2,
        ),
      ],
    );

    await tester.pumpWidget(_wrap(ManufacturingPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ManufacturingPage)));
    final editButtons = find.byTooltip(tr.text('edit'));
    expect(editButtons, findsOneWidget);
    await tester.tap(editButtons);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final removeButtons = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byIcon(Icons.delete_outline),
    );
    expect(removeButtons, findsNWidgets(2));
    await tester.tap(removeButtons.last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byIcon(Icons.delete_outline),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text(tr.text('save')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final saved = store.inventory.billsOfMaterials.singleWhere(
      (item) => item.id == bom.id,
    );
    expect(saved.components, hasLength(1));
    expect(saved.components.single.productId, 'w13-delete-raw-a');
    expect(saved.components.single.quantity, 2);
    final persistedLines = await SqliteMigrationManager.database!.customSelect(
      'SELECT product_id, quantity FROM bill_of_materials_lines '
      'WHERE bill_of_material_id = ? ORDER BY line_no',
      variables: <Variable<Object>>[Variable<String>(bom.id)],
    ).get();
    expect(persistedLines, hasLength(1));
    expect(persistedLines.single.read<String>('product_id'), 'w13-delete-raw-a');
    expect(persistedLines.single.read<double>('quantity'), 2);

    final rawWarehouse = await store.inventory.createWarehouse(
      name: 'W13 Cross Module Raw',
    );
    final finishedWarehouse = await store.inventory.createWarehouse(
      name: 'W13 Cross Module Finished',
    );
    await store.inventory.adjustStock(
      productId: 'w13-delete-raw-a',
      warehouseId: rawWarehouse.id,
      quantityDelta: 10,
      reason: 'Seed retained BOM component for cross-module edit behavior',
    );
    await store.inventory.adjustStock(
      productId: 'w13-delete-raw-b',
      warehouseId: rawWarehouse.id,
      quantityDelta: 10,
      reason: 'Seed removed BOM component for cross-module edit behavior',
    );
    final order = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 1,
      rawMaterialsWarehouseId: rawWarehouse.id,
      finishedGoodsWarehouseId: finishedWarehouse.id,
    );
    await store.inventory.finishManufacturingOrder(
      orderId: order.id,
      actualQuantity: 1,
    );
    final rawBalances = await SqliteMigrationManager.database!.customSelect(
      'SELECT product_id, SUM(quantity) AS quantity '
      'FROM inventory_batch_balances WHERE store_id = ? AND warehouse_id = ? '
      'AND product_id IN (?, ?) GROUP BY product_id',
      variables: <Variable<Object>>[
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(rawWarehouse.id),
        const Variable<String>('w13-delete-raw-a'),
        const Variable<String>('w13-delete-raw-b'),
      ],
    ).get();
    final quantityByProduct = <String, double>{
      for (final row in rawBalances)
        row.read<String>('product_id'): row.read<double>('quantity'),
    };
    expect(quantityByProduct['w13-delete-raw-a'], 8);
    expect(quantityByProduct['w13-delete-raw-b'], 10);
  });

  // AUD-T01C-W13-MFG-014-PERMISSIONS
  // AUD-T01C-W13-MFG-015-PERMISSIONS
  // AUD-T01C-W13-MFG-013-PERMISSIONS
  // AUD-T01C-W13-MFG-012-PERMISSIONS
  // AUD-T01C-W13-MFG-011-PERMISSIONS

  // AUD-T01C-W13-MFG-013-PHYSICAL_READS_WRITES
  // AUD-T01C-W13-MFG-013-CROSS_MODULE

  // AUD-T01C-W13-MFG-012-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-012-PHYSICAL_READS_WRITES

  // AUD-T01C-M02-W3-MFG-012-INVALID-BOUNDARY-02
  testWidgets(
      'AUD-T01C-M02-W3-MFG-012-INVALID-BOUNDARY-02 print remains unavailable without a selected order',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w3-mfg012-unselected-raw',
      code: 'W3-MFG012-RAW',
      name: 'W3 MFG012 raw',
      stock: 0,
      cost: 4,
    ));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w3-mfg012-unselected-finished',
      code: 'W3-MFG012-FINISHED',
      name: 'W3 MFG012 finished',
      stock: 0,
      cost: 0,
    ));
    final raw = await store.inventory.createWarehouse(
      name: 'W3 MFG012 raw warehouse',
    );
    final finished = await store.inventory.createWarehouse(
      name: 'W3 MFG012 finished warehouse',
    );
    await store.inventory.adjustStock(
      productId: 'w3-mfg012-unselected-raw',
      warehouseId: raw.id,
      quantityDelta: 2,
      reason: 'Seed stock for unselected print boundary',
    );
    final bom = await store.inventory.createBillOfMaterials(
      name: 'W3 MFG012 unselected print recipe',
      outputProductId: 'w3-mfg012-unselected-finished',
      outputQuantity: 1,
      components: const <BillOfMaterialsLine>[
        BillOfMaterialsLine(
          productId: 'w3-mfg012-unselected-raw',
          productName: 'W3 MFG012 raw',
          quantity: 1,
          unitCost: 4,
        ),
      ],
    );
    final started = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 1,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    final order = await store.inventory.finishManufacturingOrder(
      orderId: started.id,
      actualQuantity: 1,
    );
    final db = SqliteMigrationManager.database!;
    final movementsBefore = await db.customSelect(
      'SELECT COUNT(*) AS n FROM stock_movements WHERE reference_id = ? AND deleted_at = ?',
      variables: <Variable<Object>>[
        Variable<String>(order.id),
        const Variable<String>(''),
      ],
    ).getSingle();
    final eventsBefore = await db.customSelect(
      'SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = ? AND entity_id = ?',
      variables: <Variable<Object>>[
        const Variable<String>('manufacturing_order'),
        Variable<String>(order.id),
      ],
    ).getSingle();

    await tester.pumpWidget(_wrap(ManufacturingPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ManufacturingPage)));
    await tester.tap(find.text(tr.text('manufacturing_orders')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final printButton = find.widgetWithText(FilledButton, 'Print selected');
    expect(printButton, findsOneWidget);
    expect(tester.widget<FilledButton>(printButton).onPressed, isNull);
    await tester.tap(printButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.text('Print options'), findsNothing);
    expect(
      (await db.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements WHERE reference_id = ? AND deleted_at = ?',
        variables: <Variable<Object>>[
          Variable<String>(order.id),
          const Variable<String>(''),
        ],
      ).getSingle()).data['n'],
      movementsBefore.data['n'],
    );
    expect(
      (await db.customSelect(
        'SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('manufacturing_order'),
          Variable<String>(order.id),
        ],
      ).getSingle()).data['n'],
      eventsBefore.data['n'],
    );
  });

  // AUD-T01C-W13-MFG-013-INVALID_BOUNDARY
}
