import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/manufacturing_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _CapturedSelectedOrderPrintingPlatform extends PrintingPlatform {
  LayoutCallback? capturedLayout;
  String? capturedName;

  @override
  Future<PrintingInfo> info() async => PrintingInfo.unavailable;

  @override
  Future<bool> layoutPdf(
    Printer? printer,
    LayoutCallback onLayout,
    String name,
    PdfPageFormat format,
    bool dynamicLayout,
    bool usePrinterSettings,
    OutputType outputType,
    bool forceCustomPrintPaper,
    bool windowsModernDialog,
  ) async {
    capturedLayout = onLayout;
    capturedName = name;
    return true;
  }

  @override
  Future<List<Printer>> listPrinters() async => const <Printer>[];

  @override
  Future<Printer?> pickPrinter(Rect bounds) async => null;

  @override
  Future<bool> sharePdf(
    Uint8List bytes,
    String filename,
    Rect bounds,
    String? subject,
    String? body,
    List<String>? emails,
  ) async => true;

  @override
  Future<Uint8List> convertHtml(
    String html,
    String? baseUrl,
    PdfPageFormat format,
  ) async => Uint8List(0);

  @override
  Stream<PdfRaster> raster(
    Uint8List document,
    List<int>? pages,
    double dpi,
  ) async* {}
}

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

  testWidgets(
    'AUD-T01C-M02-W1-MFG-012-N-01 selected manufacturing order reaches successful PDF callback',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      const rawId = 'm02-w1-mfg012-normal-raw';
      const outputId = 'm02-w1-mfg012-normal-output';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: rawId,
          code: 'M02-W1-MFG012-NR',
          name: 'MFG-012 normal raw item',
          stock: 0,
          cost: 3,
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: outputId,
          code: 'M02-W1-MFG012-NO',
          name: 'MFG-012 normal finished item',
          stock: 0,
        ),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-mfg012-normal-operator',
          fullName: 'Manufacturing operator',
          username: 'm02-w1-mfg012-normal-operator',
          passwordHash: '',
          roleId: 'm02-w1-mfg012-normal-role',
        ),
        currentRole: 'Manufacturing operator',
        permissions: const <String>{
          AppPermission.inventoryManufacturingManage,
          AppPermission.inventoryWarehousesManage,
        },
        rememberLogin: false,
      );
      final bom = await store.inventory.createBillOfMaterials(
        name: 'MFG-012 normal selected-print recipe',
        outputProductId: outputId,
        outputQuantity: 2,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: rawId,
            productName: 'MFG-012 normal raw item',
            quantity: 3,
            unitCost: 3,
          ),
        ],
      );
      final rawWarehouse = await store.inventory.createWarehouse(
        name: 'MFG-012 normal raw warehouse',
        code: 'M02-W1-MFG012-NR',
      );
      final finishedWarehouse = await store.inventory.createWarehouse(
        name: 'MFG-012 normal finished warehouse',
        code: 'M02-W1-MFG012-NO',
      );
      final order = await store.inventory.startManufacturingOrder(
        bomId: bom.id,
        quantity: 4,
        rawMaterialsWarehouseId: rawWarehouse.id,
        finishedGoodsWarehouseId: finishedWarehouse.id,
      );
      final database = SqliteMigrationManager.database!;
      final orderBefore = await database.customSelect(
        '''SELECT id, bom_id, order_no, status, quantity
           FROM manufacturing_orders WHERE id = ? AND deleted_at = '' ''',
        variables: <Variable<Object>>[Variable<String>(order.id)],
      ).getSingle();
      expect(orderBefore.read<String>('bom_id'), bom.id);
      expect(orderBefore.read<String>('status'), 'in_progress');
      expect(orderBefore.read<double>('quantity'), 4);
      final syncCountBefore = await database.customSelect(
        '''SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'manufacturing_order' AND entity_id = ?''',
        variables: <Variable<Object>>[Variable<String>(order.id)],
      ).getSingle();

      final previousPlatform = PrintingPlatform.instance;
      final capturedPlatform = _CapturedSelectedOrderPrintingPlatform();
      PrintingPlatform.instance = capturedPlatform;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.pumpWidget(_manufacturingHarness(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manufacturing orders'));
      await tester.pumpAndSettle();
      final orderSelector = find.widgetWithText(CheckboxListTile, order.orderNo);
      expect(orderSelector, findsOneWidget);
      await tester.tap(orderSelector);
      await tester.pumpAndSettle();
      final printSelected =
          find.widgetWithText(FilledButton, 'Print selected');
      expect(tester.widget<FilledButton>(printSelected).onPressed, isNotNull);
      await tester.tap(printSelected);
      await tester.pumpAndSettle();
      expect(find.text('Print options'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Print'));
      await tester.pumpAndSettle();

      expect(capturedPlatform.capturedName, 'manufacturing-orders-1');
      expect(capturedPlatform.capturedLayout, isNotNull);
      final artifact = await capturedPlatform.capturedLayout!(PdfPageFormat.a4);
      expect(String.fromCharCodes(artifact.take(5)), '%PDF-');
      expect(artifact.length, greaterThan(500));
      final orderAfter = await database.customSelect(
        '''SELECT id, bom_id, order_no, status, quantity
           FROM manufacturing_orders WHERE id = ? AND deleted_at = '' ''',
        variables: <Variable<Object>>[Variable<String>(order.id)],
      ).getSingle();
      expect(orderAfter.read<String>('id'), order.id);
      expect(orderAfter.read<String>('bom_id'), bom.id);
      expect(orderAfter.read<String>('order_no'), order.orderNo);
      expect(orderAfter.read<String>('status'), 'in_progress');
      expect(orderAfter.read<double>('quantity'), 4);
      final syncCountAfter = await database.customSelect(
        '''SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'manufacturing_order' AND entity_id = ?''',
        variables: <Variable<Object>>[Variable<String>(order.id)],
      ).getSingle();
      expect(
        syncCountAfter.read<int>('n'),
        syncCountBefore.read<int>('n'),
      );
    },
  );
}
