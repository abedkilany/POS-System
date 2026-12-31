import 'dart:convert';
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
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _SaleReturnPrintObserver extends PrintingPlatform {
  final names = <String>[];
  final outputs = <Uint8List>[];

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
    names.add(name);
    outputs.add(await onLayout(format));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only sales-return PDF dispatch is observed.');
}

Widget _page(SalesPage page) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: page),
    );

Future<Map<String, Object?>> _snapshot(
  dynamic database, {
  required String saleId,
  required String noteId,
}) async {
  Future<List<Map<String, Object?>>> rows(String sql,
      List<Variable<Object>> variables) async =>
      (await database.customSelect(sql, variables: variables).get())
          .map((row) => Map<String, Object?>.from(row.data))
          .toList(growable: false);

  final relatedIds = <Variable<Object>>[
    Variable<String>(saleId),
    Variable<String>(noteId),
  ];
  return <String, Object?>{
    'sale': await rows(
      'SELECT * FROM sales WHERE id = ? ORDER BY id',
      <Variable<Object>>[Variable<String>(saleId)],
    ),
    'sale_items': await rows(
      'SELECT * FROM sale_items WHERE sale_id = ? ORDER BY line_no, id',
      <Variable<Object>>[Variable<String>(saleId)],
    ),
    'credit_note_settings': await rows(
      '''SELECT key, value FROM settings WHERE key = 'credit_notes_v1'
         UNION ALL
         SELECT key, value FROM local_key_values WHERE key = 'credit_notes_v1'
         ORDER BY key, value''',
      const <Variable<Object>>[],
    ),
    'stock_movements': await rows(
      'SELECT * FROM stock_movements WHERE reference_id IN (?, ?) ORDER BY id',
      relatedIds,
    ),
    'journal_entries': await rows(
      'SELECT * FROM journal_entries WHERE reference_id IN (?, ?) ORDER BY id',
      relatedIds,
    ),
    'journal_lines': await rows(
      '''SELECT jl.* FROM journal_lines jl
         JOIN journal_entries je ON je.id = jl.entry_id
         WHERE je.reference_id IN (?, ?) ORDER BY jl.entry_id, jl.line_no, jl.id''',
      relatedIds,
    ),
    'account_transactions': await rows(
      'SELECT * FROM account_transactions WHERE reference_id IN (?, ?) ORDER BY id',
      relatedIds,
    ),
    'cash_ledger': await rows(
      '''SELECT * FROM cash_ledger_transactions
         WHERE reference_id IN (?, ?) ORDER BY id''',
      relatedIds,
    ),
    'audit': await rows(
      '''SELECT * FROM audit_logs
         WHERE entity_id IN (?, ?)
         ORDER BY created_at, id''',
      relatedIds,
    ),
    'sync_events': await rows(
      'SELECT * FROM sync_events WHERE entity_id IN (?, ?) ORDER BY id',
      relatedIds,
    ),
  };
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W3-SAL020 physical sale-return read and print dispatch preserve persisted state',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w3-sal020-product';
      const productName = 'M01 W3 return print product';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M01-W3-SAL020',
        name: productName,
        stock: 10,
        price: 12,
        cost: 4,
      ));
      final sale = await store.commerce.createSale(
        customerName: 'M01 W3 return print customer',
        paymentMethod: 'Cash',
        paymentStatus: 'paid',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: productName,
            quantity: 2,
            unitPrice: 12,
            unitName: 'pcs',
          ),
        ],
      );
      final note = await store.commerce.returnSale(
        sale.id,
        returnedQuantities: const <String, double>{productId: 1},
      );
      final database = SqliteMigrationManager.database!;
      final persistedSale = await database.customSelect(
        'SELECT invoice_no, returned_amount FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final rawNotes = await database.customSelect(
        '''SELECT value FROM settings WHERE key = 'credit_notes_v1' LIMIT 1''',
      ).getSingle();
      final persistedNotes = (jsonDecode(rawNotes.read<String>('value')) as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      final persistedNote = persistedNotes.singleWhere(
        (item) => item['id'] == note.id,
      );
      expect(persistedSale.read<String>('invoice_no'), sale.invoiceNo);
      expect((persistedSale.data['returned_amount'] as num).toDouble(), 12);
      expect(persistedNote['originalSaleId'], sale.id);
      expect(persistedNote['creditNoteNo'], note.creditNoteNo);
      expect(persistedNote['amount'], 12);
      expect((persistedNote['items'] as List).single['quantity'], 1);

      await tester.pumpWidget(_page(SalesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.text(tr.text('recent_invoices')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(note.creditNoteNo), findsOneWidget);

      final beforePrint = await _snapshot(
        database,
        saleId: sale.id,
        noteId: note.id,
      );
      final previousPlatform = PrintingPlatform.instance;
      final observer = _SaleReturnPrintObserver();
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.tap(find.text(note.creditNoteNo));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('print_invoice')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(observer.names, <String>[note.creditNoteNo]);
      expect(observer.outputs, hasLength(1));
      expect(String.fromCharCodes(observer.outputs.single.take(4)), '%PDF');
      final afterPrint = await _snapshot(
        database,
        saleId: sale.id,
        noteId: note.id,
      );
      expect(afterPrint, beforePrint);
      expect(tester.takeException(), isNull);
    },
  );
}
