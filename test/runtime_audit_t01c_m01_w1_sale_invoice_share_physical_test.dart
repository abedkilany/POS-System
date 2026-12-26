import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printing/src/interface.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _SaleInvoicePhysicalShareObserver extends PrintingPlatform {
  int calls = 0;
  String filename = '';
  String header = '';
  int byteLength = 0;

  @override
  Future<bool> sharePdf(
    Uint8List bytes,
    String filename,
    Rect bounds,
    String? subject,
    String? body,
    List<String>? emails,
  ) async {
    calls += 1;
    this.filename = filename;
    header = String.fromCharCodes(bytes.take(5));
    byteLength = bytes.length;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only sale invoice share dispatch is observed.');
}

Widget _salesApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    );

Future<List<Map<String, Object?>>> _rows(
  String sql,
  List<Variable<Object>> variables,
) async =>
    (await SqliteMigrationManager.database!.customSelect(
      sql,
      variables: variables,
    ).get())
        .map((row) => Map<String, Object?>.from(row.data))
        .toList(growable: false);

Future<Map<String, Object?>> _salePhysicalSnapshot(String saleId) async {
  final saleIdVariable = Variable<String>(saleId);
  final salePrefixVariable = Variable<String>('${saleId}:sale_edit:%');
  return <String, Object?>{
    'sale': await _rows(
      'SELECT * FROM sales WHERE id = ?',
      <Variable<Object>>[saleIdVariable],
    ),
    'sale_items': await _rows(
      'SELECT * FROM sale_items WHERE sale_id = ? ORDER BY line_no, id',
      <Variable<Object>>[saleIdVariable],
    ),
    'journal_entries': await _rows(
      "SELECT * FROM journal_entries "
      "WHERE reference_type IN ('sale', 'sale_reversal') "
      'AND (reference_id = ? OR reference_id LIKE ?) ORDER BY id',
      <Variable<Object>>[saleIdVariable, salePrefixVariable],
    ),
    'journal_lines': await _rows(
      "SELECT jl.* FROM journal_lines jl "
      'JOIN journal_entries je ON je.id = jl.entry_id '
      "WHERE je.reference_type IN ('sale', 'sale_reversal') "
      'AND (je.reference_id = ? OR je.reference_id LIKE ?) '
      'ORDER BY jl.entry_id, jl.line_no, jl.id',
      <Variable<Object>>[saleIdVariable, salePrefixVariable],
    ),
    'account_transactions': await _rows(
      'SELECT * FROM account_transactions WHERE reference_id = ? '
      'ORDER BY id',
      <Variable<Object>>[saleIdVariable],
    ),
    'cash_ledger_transactions': await _rows(
      'SELECT * FROM cash_ledger_transactions WHERE reference_id = ? '
      'ORDER BY id',
      <Variable<Object>>[saleIdVariable],
    ),
    'stock_movements': await _rows(
      'SELECT * FROM stock_movements WHERE reference_id = ? ORDER BY id',
      <Variable<Object>>[saleIdVariable],
    ),
    'sync_events': await _rows(
      "SELECT * FROM sync_events WHERE entity_type = 'sale' "
      'AND entity_id = ? ORDER BY id',
      <Variable<Object>>[saleIdVariable],
    ),
    'store_profile': await _rows(
      'SELECT key, value, updated_at FROM settings WHERE key = ?',
      const <Variable<Object>>[Variable<String>('store_profile_v5')],
    ),
  };
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-W01-SAL019-PHYSICAL share dispatch reads invoice context and leaves persisted state unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-sal019-physical-product',
          code: 'M01-W1-SAL019-PHYSICAL',
          name: 'M01 W1 Physical Share Product',
          stock: 4,
          price: 12,
          cost: 5,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w1-sal019-physical-customer',
        customerName: 'M01 W1 Physical Share Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'm01-w1-sal019-physical-product',
            productName: 'M01 W1 Physical Share Product',
            quantity: 1,
            unitPrice: 12,
          ),
        ],
      );
      final observer = _SaleInvoicePhysicalShareObserver();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.text(tr.text('recent_invoices')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(sale.invoiceNo).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final beforeShare = await _salePhysicalSnapshot(sale.id);
      expect(beforeShare['sale'], hasLength(1));
      expect(beforeShare['sale_items'], hasLength(1));
      final persistedSale =
          (beforeShare['sale'] as List<Map<String, Object?>>).single;
      expect(persistedSale['posted_snapshot_json'], isNotEmpty);
      await tester.tap(find.widgetWithText(
        OutlinedButton,
        tr.text('share_pdf'),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final afterShare = await _salePhysicalSnapshot(sale.id);

      expect(observer.calls, 1);
      expect(observer.filename, '${sale.invoiceNo}.pdf');
      expect(observer.header, '%PDF-');
      expect(observer.byteLength, greaterThan(5));
      expect(afterShare, equals(beforeShare));
      expect(store.commerce.sales.where((item) => item.id == sale.id),
          hasLength(1));
    },
  );
}
