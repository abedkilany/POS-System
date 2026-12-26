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

class _SaleDeliveryPrintObserver extends PrintingPlatform {
  String? documentName;
  Uint8List? output;
  int calls = 0;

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
    documentName = name;
    output = await onLayout(format);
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

  // AUD-T01C-M01-W3-DLV004-CROSS_MODULE
  testWidgets(
    'sale line is persisted on its delivery note and the selected note reaches the print platform',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.catalog.addOrUpdateProduct(Product(
          id: 'm01-w3-dlv004-cross-product',
          code: 'W3-DLV004-CROSS',
          name: 'Cross-module item',
          price: 12.5,
          cost: 5,
          stock: 10,
          category: 'Audit',
        ));
        final sale = await ready.commerce.createSale(
          customerName: 'Cross-module customer',
          paymentMethod: 'Cash',
          paymentStatus: 'paid',
          items: const <SaleItem>[
            SaleItem(
              productId: 'm01-w3-dlv004-cross-product',
              productName: 'Cross-module item',
              unitPrice: 12.5,
              quantity: 3,
              unitName: 'pcs',
            ),
          ],
        );
        final note = await ready.commerce.createDeliveryNoteFromSale(sale.id);
        await ready.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w3-dlv004-cross-operator',
            fullName: 'Delivery operator',
            username: 'm01-w3-dlv004-cross-operator',
            roleId: 'm01-w3-dlv004-cross-operator',
            passwordHash: '',
            extraPermissions: <String>{AppPermission.deliveryNotesManage},
          ),
          currentRole: 'Delivery operator',
          permissions: <String>{AppPermission.deliveryNotesManage},
          rememberLogin: false,
        );
        return (store: ready, saleId: sale.id, noteId: note.id);
      }))!;
      final note = store.store.commerce.deliveryNotes
          .singleWhere((item) => item.id == store.noteId);

      final before = await tester.runAsync(() async {
        final parent = await SqliteMigrationManager.database!.customSelect(
          'SELECT sale_id, invoice_no, customer_name FROM delivery_notes '
          'WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(note.id)],
        ).getSingle();
        final detail = await SqliteMigrationManager.database!.customSelect(
          'SELECT product_id, product_name, quantity, unit_name '
          'FROM delivery_note_items WHERE delivery_note_id = ? AND line_no = 0',
          variables: <Variable<Object>>[Variable<String>(note.id)],
        ).getSingle();
        return <String, Object?>{
          'saleId': parent.read<String>('sale_id'),
          'invoiceNo': parent.read<String>('invoice_no'),
          'customer': parent.read<String>('customer_name'),
          'productId': detail.read<String>('product_id'),
          'product': detail.read<String>('product_name'),
          'quantity': detail.read<double>('quantity'),
          'unit': detail.read<String>('unit_name'),
        };
      });
      expect(before!['saleId'], store.saleId);
      expect(before['invoiceNo'], isNotEmpty);
      expect(before['customer'], 'Cross-module customer');
      expect(before['productId'], 'm01-w3-dlv004-cross-product');
      expect(before['product'], 'Cross-module item');
      expect(before['quantity'], 3);
      expect(before['unit'], 'pcs');

      final observer = _SaleDeliveryPrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_page(store.store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(note.deliveryNo));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Print'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(observer.calls, 1);
      expect(observer.documentName, contains(note.deliveryNo));
      expect(String.fromCharCodes(observer.output!), startsWith('%PDF-'));
      expect(observer.output!.length, greaterThan(400));

      final after = await tester.runAsync(() async {
        final parent = await SqliteMigrationManager.database!.customSelect(
          'SELECT sale_id, invoice_no, customer_name FROM delivery_notes '
          'WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(note.id)],
        ).getSingle();
        final detail = await SqliteMigrationManager.database!.customSelect(
          'SELECT product_id, product_name, quantity, unit_name '
          'FROM delivery_note_items WHERE delivery_note_id = ? AND line_no = 0',
          variables: <Variable<Object>>[Variable<String>(note.id)],
        ).getSingle();
        return <String, Object?>{
          'saleId': parent.read<String>('sale_id'),
          'invoiceNo': parent.read<String>('invoice_no'),
          'customer': parent.read<String>('customer_name'),
          'productId': detail.read<String>('product_id'),
          'product': detail.read<String>('product_name'),
          'quantity': detail.read<double>('quantity'),
          'unit': detail.read<String>('unit_name'),
        };
      });
      expect(after, before);
      expect(tester.takeException(), isNull);
    },
  );
}
