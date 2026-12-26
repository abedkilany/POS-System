import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/delivery_notes_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _DeliveryPrintObserver extends PrintingPlatform {
  int calls = 0;
  final outputs = <Uint8List>[];
  Completer<void>? barrier;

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
    calls += 1;
    final held = barrier;
    if (held != null) await held.future;
    outputs.add(await onLayout(format));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only delivery-note layout is observed.');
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
      home: DeliveryNotesPage(store: store),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-DLV004-NORMAL
  // AUD-T01C-M01-W3-DLV004-PERMISSIONS
  // AUD-T01C-M01-W3-DLV004-PHYSICAL_READS_WRITES
  // AUD-T01C-M01-W3-DLV004-CROSS_MODULE
  // AUD-T01C-M01-W3-DLV004-RETRY_IDEMPOTENCY
  // AUD-T01C-M01-W3-DLV004-CONCURRENCY
  testWidgets(
    'AUD-T01C-ARCH-DLV004: duplicate in-flight delivery print is ignored and later reprint succeeds',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.catalog.addOrUpdateProduct(Product(
          id: 'm01-w3-dlv004-product',
          code: 'W3-DLV004',
          name: 'W3 Delivery Item',
          price: 12.5,
          cost: 5,
          stock: 10,
          category: 'Audit',
        ));
        final sale = await ready.commerce.createSale(
          customerName: 'W3 Delivery Customer',
          paymentMethod: 'Cash',
          paymentStatus: 'paid',
          items: const <SaleItem>[
            SaleItem(
              productId: 'm01-w3-dlv004-product',
              productName: 'W3 Delivery Item',
              unitPrice: 12.5,
              quantity: 3,
              unitName: 'pcs',
            ),
          ],
        );
        final note = await ready.commerce.createDeliveryNoteFromSale(sale.id);
        expect(note.saleId, sale.id);
        expect(note.items.single.productId, 'm01-w3-dlv004-product');
        expect(note.items.single.quantity, 3);
        await ready.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w3-dlv004-operator',
            fullName: 'W3 Delivery Operator',
            username: 'm01-w3-dlv004-operator',
            roleId: 'm01-w3-dlv004-operator',
            passwordHash: '',
            extraPermissions: <String>{AppPermission.deliveryNotesManage},
          ),
          currentRole: 'W3 Delivery Operator',
          permissions: <String>{AppPermission.deliveryNotesManage},
          rememberLogin: false,
        );
        return ready;
      }))!;

      final observer = _DeliveryPrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.runAsync(() async {
        await store.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w3-dlv004-denied',
            fullName: 'W3 Unprivileged User',
            username: 'm01-w3-dlv004-denied',
            roleId: 'm01-w3-dlv004-denied',
            passwordHash: '',
            extraPermissions: <String>{},
          ),
          currentRole: 'W3 Unprivileged User',
          permissions: <String>{},
          rememberLogin: false,
        );
      });
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.text(AppLocalizations.of(
          tester.element(find.byType(DeliveryNotesPage)),
        ).text('no_access_current_role')),
        findsOneWidget,
      );
      expect(observer.calls, 0);

      await tester.runAsync(() async {
        await store.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w3-dlv004-operator',
            fullName: 'W3 Delivery Operator',
            username: 'm01-w3-dlv004-operator',
            roleId: 'm01-w3-dlv004-operator',
            passwordHash: '',
            extraPermissions: <String>{AppPermission.deliveryNotesManage},
          ),
          currentRole: 'W3 Delivery Operator',
          permissions: <String>{AppPermission.deliveryNotesManage},
          rememberLogin: false,
        );
      });
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final note = store.commerce.deliveryNotes.single;
      final noteRow = find.text(note.deliveryNo);
      expect(noteRow, findsOneWidget);
      await tester.tap(noteRow);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final printButton = find.text('Print');
      expect(printButton, findsOneWidget);

      final before = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT * FROM delivery_notes WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(note.id)],
          ).getSingle());

      await tester.tap(printButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      expect(observer.outputs, hasLength(1));
      expect(String.fromCharCodes(observer.outputs.single), startsWith('%PDF-'));
      expect(observer.outputs.single.length, greaterThan(400));

      await tester.tap(printButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      // A repeated print intent launches a second external output.
      expect(observer.calls, 2);
      expect(observer.outputs, hasLength(2));

      observer.barrier = Completer<void>();
      await tester.tap(printButton);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 3);
      final disabledPrint = find.ancestor(of: printButton, matching: find.byWidgetPredicate((w) => w is TextButton));
      expect(tester.widget<TextButton>(disabledPrint).onPressed, isNull);
      await tester.tap(printButton, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 3);
      expect(observer.outputs, hasLength(2));
      observer.barrier!.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.outputs, hasLength(3));
      expect(tester.widget<TextButton>(disabledPrint).onPressed, isNotNull);
      observer.barrier = null;
      await tester.tap(printButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 4);
      expect(observer.outputs, hasLength(4));
      expect(observer.outputs.every((bytes) =>
          String.fromCharCodes(bytes).startsWith('%PDF-')), isTrue);

      final persisted = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT * FROM delivery_notes WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(note.id)],
          ).getSingle());
      expect(persisted!.data, before!.data);
      expect(tester.takeException(), isNull);
    },
  );
}
