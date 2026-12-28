import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/inventory_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _DeferredPrintingPlatform extends PrintingPlatform {
  final Completer<bool> result = Completer<bool>();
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
    await onLayout(format);
    return result.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-R12-A06-W2-INV025-I-01 overlap dispatches once and later reprint is allowed',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      final warehouse = await store.inventory.createWarehouse(
        name: 'R12 print warehouse',
        code: 'R12-PRINT',
      );
      final product = support.phase5Product(
        id: 'r12-inv025-print-product',
        code: 'R12-PRINT-P',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(product);
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: warehouse.id,
        quantityDelta: 3,
        reason: 'R12 inventory print idempotency witness',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r12-inv025-printer',
          fullName: 'R12 Print Reader',
          username: 'r12-inv025-printer',
          passwordHash: '',
          roleId: 'r12-inv025-printer',
          extraPermissions: <String>{AppPermission.inventoryWarehousesManage},
        ),
        currentRole: 'R12 Print Reader',
        permissions: <String>{AppPermission.inventoryWarehousesManage},
        rememberLogin: false,
      );

      final previousPlatform = PrintingPlatform.instance;
      final platform = _DeferredPrintingPlatform();
      PrintingPlatform.instance = platform;
      addTearDown(() {
        PrintingPlatform.instance = previousPlatform;
        if (!platform.result.isCompleted) platform.result.complete(false);
      });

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

      final printButton = find.byTooltip('Print warehouse inventory');
      expect(printButton, findsOneWidget);
      await tester.tap(printButton);
      await tester.pump();
      for (var frame = 0; frame < 10 && platform.dispatches == 0; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(platform.dispatches, 1);
      expect(tester.widget<IconButton>(printButton).onPressed, isNull);

      await tester.tap(printButton, warnIfMissed: false);
      await tester.pump();
      expect(platform.dispatches, 1);

      platform.result.complete(true);
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(tester.widget<IconButton>(printButton).onPressed, isNotNull);
      expect(platform.dispatches, 1);

      await tester.tap(printButton);
      await tester.pump();
      for (var frame = 0; frame < 10 && platform.dispatches < 2; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(platform.dispatches, 2);
    },
  );
}
