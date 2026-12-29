import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/inventory_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/print_settings.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _InventoryPrintPlatform extends PrintingPlatform {
  bool throwBeforeLayout = false;
  bool throwAfterFirstLayout = false;
  bool accepted = true;
  int dispatches = 0;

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
    dispatches++;
    if (throwBeforeLayout) throw StateError('pre-layout failure');
    await onLayout(format);
    if (throwAfterFirstLayout && dispatches == 1) {
      throw StateError('post-layout uncertain failure');
    }
    return accepted;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<AppStore> _readyInventoryPrintStore() async {
  final store = await support.readyPhase5SqliteStore();
  final warehouse = await store.inventory.createWarehouse(
    name: 'R17 print warehouse',
    code: 'R17-PRINT',
  );
  final product = support.phase5Product(
    id: 'r17-inventory-print-product',
    code: 'R17-INV-PRINT-P',
    stock: 0,
  );
  await store.catalog.addOrUpdateProduct(product);
  await store.inventory.adjustStock(
    productId: product.id,
    warehouseId: warehouse.id,
    quantityDelta: 3,
    reason: 'R17 warehouse inventory print witness',
  );
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'r17-inventory-printer',
      fullName: 'R17 Inventory Printer',
      username: 'r17-inventory-printer',
      passwordHash: '',
      roleId: 'r17-inventory-printer-role',
      extraPermissions: <String>{AppPermission.inventoryWarehousesManage},
    ),
    currentRole: 'r17-inventory-printer-role',
    permissions: const <String>{AppPermission.inventoryWarehousesManage},
    rememberLogin: false,
  );
  return store;
}

Future<void> _openWarehouseTab(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
    home: Scaffold(body: InventoryPage(store: store)),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Warehouses'));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'PDF build failure happens before platform dispatch and layout signal',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final platform = _InventoryPrintPlatform();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = platform;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);
      var layoutProduced = false;

      await expectLater(
        PrintService.printPdf(
          context: null,
          profile: store.runtime.profile,
          documentKey: PrintDocumentKeys.warehouseInventory,
          bytesBuilder: (_) async => throw StateError('PDF build failed'),
          name: 'r17-inventory-print',
          defaultFormat: PdfPageFormat.a4,
          onLayoutProduced: () => layoutProduced = true,
        ),
        throwsStateError,
      );

      expect(layoutProduced, isFalse);
      expect(platform.dispatches, 0);
    },
  );

  testWidgets(
    'false platform result is reported without an automatic retry',
    (tester) async {
      final store = await _readyInventoryPrintStore();
      final previousPlatform = PrintingPlatform.instance;
      final platform = _InventoryPrintPlatform()..accepted = false;
      PrintingPlatform.instance = platform;
      addTearDown(() {
        PrintingPlatform.instance = previousPlatform;
      });

      await _openWarehouseTab(tester, store);
      await tester.tap(find.byTooltip('Print warehouse inventory'));
      await tester.pumpAndSettle();

      expect(platform.dispatches, 1);
      expect(find.text('Print was canceled or not accepted.'), findsOneWidget);
      expect(find.text('Print status unknown'), findsNothing);
    },
  );

  testWidgets(
    'failure before layout shows a definite no-send result',
    (tester) async {
      final store = await _readyInventoryPrintStore();
      final previousPlatform = PrintingPlatform.instance;
      final platform = _InventoryPrintPlatform()..throwBeforeLayout = true;
      PrintingPlatform.instance = platform;
      addTearDown(() {
        PrintingPlatform.instance = previousPlatform;
      });

      await _openWarehouseTab(tester, store);
      await tester.tap(find.byTooltip('Print warehouse inventory'));
      await tester.pumpAndSettle();

      expect(platform.dispatches, 1);
      expect(find.textContaining('Print failed before sending:'), findsOneWidget);
      expect(find.text('Print status unknown'), findsNothing);
    },
  );

  testWidgets(
    'unknown post-layout result asks before retry; later print is explicit',
    (tester) async {
      final store = await _readyInventoryPrintStore();
      final previousPlatform = PrintingPlatform.instance;
      final platform = _InventoryPrintPlatform()..throwAfterFirstLayout = true;
      PrintingPlatform.instance = platform;
      addTearDown(() {
        PrintingPlatform.instance = previousPlatform;
      });

      await _openWarehouseTab(tester, store);
      final printButton = find.byTooltip('Print warehouse inventory');
      expect(printButton, findsOneWidget);

      await tester.tap(printButton);
      await tester.pumpAndSettle();
      expect(platform.dispatches, 1);
      expect(find.text('Print status unknown'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(platform.dispatches, 1);

      await tester.tap(printButton);
      await tester.pumpAndSettle();
      expect(platform.dispatches, 2);
      expect(find.text('Print status unknown'), findsNothing);
    },
  );
}
