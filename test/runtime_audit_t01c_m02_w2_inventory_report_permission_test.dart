import 'dart:typed_data';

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

// Evidence status: NOT_RUN. The manager route reaches the platform layout
// callback; an inventory-only reader cannot dispatch the print action.
class _CapturingPrintingPlatform extends PrintingPlatform {
  int layoutCalls = 0;
  Uint8List? lastDocument;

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
    layoutCalls++;
    lastDocument = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

bool _hasPdfHeader(Uint8List? bytes) =>
    bytes != null && bytes.length > 5 && String.fromCharCodes(bytes.take(5)) == '%PDF-';

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W2-INV-025-P-01 warehouse report prints for warehouse manager and is unavailable to reader',
    (tester) async {
      final PrintingPlatform previousPlatform = PrintingPlatform.instance;
      final capture = _CapturingPrintingPlatform();
      PrintingPlatform.instance = capture;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      final AppStore store = await support.readyPhase5SqliteStore();
      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(
          printSettings: store.runtime.profile.printSettings.copyWith(
            showOptionsBeforePrint: false,
          ),
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W2 permission warehouse',
        code: 'M02-W2-PERM',
      );
      final product = support.phase5Product(
        id: 'm02-w2-permission-product',
        code: 'M02-W2-PERM-P',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(product);
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: warehouse.id,
        quantityDelta: 4,
        reason: 'permission-gated report fixture',
      );

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w2-report-manager',
          fullName: 'M02 W2 Report Manager',
          username: 'm02-w2-report-manager',
          passwordHash: '',
          roleId: 'm02-w2-report-manager',
          extraPermissions: <String>{
            AppPermission.inventoryView,
            AppPermission.inventoryWarehousesManage,
          },
        ),
        currentRole: 'M02 W2 Report Manager',
        permissions: <String>{
          AppPermission.inventoryView,
          AppPermission.inventoryWarehousesManage,
        },
        rememberLogin: false,
      );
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
      final printAction = find.byTooltip('Print warehouse inventory');
      expect(printAction, findsOneWidget);
      await tester.tap(printAction);
      await tester.pumpAndSettle();

      expect(capture.layoutCalls, 1);
      expect(_hasPdfHeader(capture.lastDocument), isTrue);
      expect(
        await support.sqliteWarehouseQuantity(
          productId: product.id,
          warehouseId: warehouse.id,
          storeId: store.runtime.identity.storeId,
        ),
        4,
      );

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w2-report-reader',
          fullName: 'M02 W2 Report Reader',
          username: 'm02-w2-report-reader',
          passwordHash: '',
          roleId: 'm02-w2-report-reader',
          extraPermissions: <String>{AppPermission.inventoryView},
        ),
        currentRole: 'M02 W2 Report Reader',
        permissions: <String>{AppPermission.inventoryView},
        rememberLogin: false,
      );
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
      expect(find.byTooltip('Print warehouse inventory'), findsNothing);
      expect(capture.layoutCalls, 1);
      expect(
        await support.sqliteWarehouseQuantity(
          productId: product.id,
          warehouseId: warehouse.id,
          storeId: store.runtime.identity.storeId,
        ),
        4,
      );
    },
  );
}
