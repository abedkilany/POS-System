import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _rawProductId = 'audit-w3-rpt014-raw';
const _outputProductId = 'audit-w3-rpt014-output';

Future<Map<String, Object?>> _persistedOrder(String orderId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
      SELECT id, order_no, status, output_product_id, output_product_name,
             actual_output_quantity, total_material_cost, total_waste_cost,
             total_eligible_cost, actual_unit_cost, journal_entry_id
      FROM manufacturing_orders WHERE id = ? AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[Variable<String>(orderId)],
  ).getSingle();
  return <String, Object?>{
    'id': row.read<String>('id'),
    'order_no': row.read<String>('order_no'),
    'status': row.read<String>('status'),
    'output_product_id': row.read<String>('output_product_id'),
    'output_product_name': row.read<String>('output_product_name'),
    'actual_output_quantity': row.read<double>('actual_output_quantity'),
    'total_material_cost': row.read<double>('total_material_cost'),
    'total_waste_cost': row.read<double>('total_waste_cost'),
    'total_eligible_cost': row.read<double>('total_eligible_cost'),
    'actual_unit_cost': row.read<double>('actual_unit_cost'),
    'journal_entry_id': row.read<String>('journal_entry_id'),
  };
}

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: AccountingPage(store: store),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-RPT014-PHYSICAL-READS-WRITES.
  testWidgets(
    'manufacturing cost report reads the persisted completed order without changing it',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: _rawProductId,
        code: 'AUD-W3-RPT014-RAW',
        name: 'RPT014 raw input',
        stock: 0,
        cost: 3,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: _outputProductId,
        code: 'AUD-W3-RPT014-OUTPUT',
        name: 'RPT014 finished output',
        stock: 0,
        cost: 0,
      ));
      final rawWarehouse = await store.inventory.createWarehouse(
        name: 'RPT014 raw warehouse',
        code: 'AUD-W3-RPT014-RAW-WH',
      );
      final finishedWarehouse = await store.inventory.createWarehouse(
        name: 'RPT014 finished warehouse',
        code: 'AUD-W3-RPT014-FIN-WH',
      );
      await store.inventory.adjustStock(
        productId: _rawProductId,
        warehouseId: rawWarehouse.id,
        quantityDelta: 6,
        reason: 'RPT014 report fixture stock',
      );
      final bom = await store.inventory.createBillOfMaterials(
        name: 'RPT014 manufacturing cost BOM',
        outputProductId: _outputProductId,
        outputQuantity: 1,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: _rawProductId,
            productName: 'RPT014 raw input',
            quantity: 3,
            unitCost: 3,
          ),
        ],
      );
      final started = await store.inventory.startManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
        rawMaterialsWarehouseId: rawWarehouse.id,
        finishedGoodsWarehouseId: finishedWarehouse.id,
      );
      final completed = await store.inventory.finishManufacturingOrder(
        orderId: started.id,
        actualQuantity: 1,
        actualConsumedQuantities: const <String, double>{
          _rawProductId: 3,
        },
      );

      final before = await _persistedOrder(completed.id);
      final reportRows = await AccountingService.manufacturingOrderCostReport();
      final report = reportRows.singleWhere((row) => row.orderId == completed.id);
      expect(report.orderNo, before['order_no']);
      expect(report.outputProductId, before['output_product_id']);
      expect(report.outputProductName, before['output_product_name']);
      expect(report.outputQuantity, before['actual_output_quantity']);
      expect(report.totalMaterialCost, before['total_material_cost']);
      expect(report.wasteValue, before['total_waste_cost']);
      expect(report.eligibleCost, before['total_eligible_cost']);
      expect(report.actualUnitCost, before['actual_unit_cost']);
      expect(report.status, before['status']);
      expect(report.journalEntryId, before['journal_entry_id']);

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Financial reports').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      await tester.tap(find.text(tr.text('inventory')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final heading = find.text('Manufacturing order cost');
      await tester.ensureVisible(heading);
      await tester.tap(heading);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(await _persistedOrder(completed.id), before);
    },
  );
}
