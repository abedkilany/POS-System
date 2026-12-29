import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/inventory/warehouse_transfer_page.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;
import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('INV-031 stale draft callback removes only its own row, is a no-op on replay, and re-add does not post',
      (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    final store = fixture.store;
    expect(store.security.hasPermission(AppPermission.inventoryWarehousesManage), isTrue);
    Future<Map<String, List<Map<String, Object?>>>> snapshot() async {
      final result = <String, List<Map<String, Object?>>>{};
      for (final table in ['products', 'warehouse_inventory', 'stock_movements',
        'stock_operations', 'warehouse_transfer_orders', 'journal_entries',
        'journal_lines', 'sync_events', 'pending_sync_changes', 'sync_queue']) {
        result[table] = (await fixture.database.customSelect('SELECT * FROM $table').get())
            .map((row) => row.data).toList();
      }
      return result;
    }
    final before = (await tester.runAsync(() async {
      await store.inventory.createWarehouse(name: 'R14 source', code: 'R14-S');
      await Future<void>.delayed(const Duration(milliseconds: 1));
      await store.inventory.createWarehouse(name: 'R14 target', code: 'R14-T');
      final source = store.inventory.warehouses.firstWhere((w) => !w.isDeleted && w.isActive);
      for (final id in ['A', 'B']) {
        await store.catalog.addOrUpdateProduct(support.phase5Product(
          id: 'r14-transfer-$id', code: 'R14-$id', name: 'R14 product $id', stock: 0,
        ));
        await store.inventory.adjustStock(
          productId: 'r14-transfer-$id', warehouseId: source.id, quantityDelta: 5,
          reason: 'R14 independent seed',
        );
      }
      await store.sync.ensureLoaded();
      return snapshot();
    }))!;
    await tester.pumpWidget(m03App(WarehouseTransferPage(store: store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(WarehouseTransferPage)));
    final remove = find.byTooltip(tr.text('remove'));
    Finder productTile(String name) => find.widgetWithText(ListTile, name);
    await tester.tap(productTile('R14 product A'));
    await tester.pumpAndSettle();
    expect(remove, findsOneWidget);
    final staleCallback = tester.widget<IconButton>(remove).onPressed!;
    await tester.tap(productTile('R14 product B'));
    await tester.pumpAndSettle();
    expect(remove, findsNWidgets(2));
    expect(find.text('R14 product A'), findsNWidgets(2));
    expect(find.text('R14 product B'), findsNWidgets(2));

    // This callback was obtained from A before B was inserted at index zero.
    staleCallback();
    await tester.pumpAndSettle();
    expect(find.text('R14 product A'), findsOneWidget);
    expect(find.text('R14 product B'), findsNWidgets(2));
    staleCallback();
    await tester.pumpAndSettle();
    expect(remove, findsOneWidget);
    expect(find.text('R14 product B'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    expect(await tester.runAsync(snapshot), before);

    // The supported draft inverse is re-add; neither operation is a posting.
    await tester.tap(productTile('R14 product A'));
    await tester.pumpAndSettle();
    expect(remove, findsNWidgets(2));
    expect(find.text('R14 product A'), findsNWidgets(2));
    expect(find.text('R14 product B'), findsNWidgets(2));
    final quantityFields = tester.widgetList<TextField>(
      find.byWidgetPredicate((widget) => widget is TextField &&
          widget.decoration?.labelText == tr.text('qty')),
    );
    expect(quantityFields, hasLength(2));
    expect(quantityFields.map((field) => field.controller!.text), everyElement('1'));
    expect(await tester.runAsync(snapshot), before);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
