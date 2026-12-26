import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _RejectedInvoiceSharePlatform extends PrintingPlatform {
  int calls = 0;
  String? filename;
  Uint8List? bytes;

  @override
  Future<bool> sharePdf(
    Uint8List pdfBytes,
    String pdfFilename,
    Rect bounds,
    String? subject,
    String? body,
    List<String>? emails,
  ) async {
    calls += 1;
    filename = pdfFilename;
    bytes = pdfBytes;
    throw StateError('simulated platform share rejection');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only PDF share rejection is observed.');
}

class _GatedInvoiceSharePlatform extends PrintingPlatform {
  _GatedInvoiceSharePlatform(this.release);

  final Completer<void> release;
  final filenames = <String>[];
  int calls = 0;

  @override
  Future<bool> sharePdf(
    Uint8List pdfBytes,
    String pdfFilename,
    Rect bounds,
    String? subject,
    String? body,
    List<String>? emails,
  ) async {
    calls += 1;
    filenames.add(pdfFilename);
    await release.future;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only gated PDF share dispatches are observed.');
}

Widget _salesPage(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: SalesPage(store: store),
    );

Future<List<Map<String, Object?>>> _rows(
  dynamic database,
  String sql,
  List<Variable<Object>> variables,
) async => (await database.customSelect(sql, variables: variables).get())
    .map((row) => Map<String, Object?>.from(row.data))
    .toList(growable: false);

Future<Map<String, List<Map<String, Object?>>>> _saleSnapshot(
  dynamic database,
  String saleId,
) async {
  final id = <Variable<Object>>[Variable<String>(saleId)];
  return <String, List<Map<String, Object?>>>{
    'sales': await _rows(database, 'SELECT * FROM sales WHERE id = ?', id),
    'sale_items': await _rows(
      database,
      'SELECT * FROM sale_items WHERE sale_id = ? ORDER BY line_no, id',
      id,
    ),
    'stock_movements': await _rows(
      database,
      'SELECT * FROM stock_movements WHERE reference_id = ? ORDER BY id',
      id,
    ),
    'journal_entries': await _rows(
      database,
      'SELECT * FROM journal_entries WHERE reference_id = ? ORDER BY id',
      id,
    ),
    'journal_lines': await _rows(
      database,
      '''
        SELECT jl.* FROM journal_lines jl
        JOIN journal_entries je ON je.id = jl.entry_id
        WHERE je.reference_id = ? ORDER BY je.id, jl.line_no, jl.id
      ''',
      id,
    ),
    'account_transactions': await _rows(
      database,
      'SELECT * FROM account_transactions WHERE reference_id = ? ORDER BY id',
      id,
    ),
    'cash_ledger': await _rows(
      database,
      'SELECT * FROM cash_ledger_transactions WHERE reference_id = ? ORDER BY id',
      id,
    ),
    'audit': await _rows(
      database,
      'SELECT * FROM audit_logs WHERE entity_id = ? ORDER BY created_at, id',
      id,
    ),
    'sync_events': await _rows(
      database,
      'SELECT * FROM sync_events WHERE entity_id = ? ORDER BY id',
      id,
    ),
  };
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W3-SAL019-INVALID-BOUNDARY: rejected invoice share is surfaced without changing sale state',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w3-sal019-share-rejected-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-SAL019-SHARE-REJECTED',
          name: 'M01 W3 share rejection item',
          stock: 8,
          price: 17,
          cost: 6,
        ),
      );
      final sale = await store.commerce.createSale(
        customerName: 'M01 W3 share rejection customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W3 share rejection item',
            unitPrice: 17,
            quantity: 2,
          ),
        ],
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w3-sal019-export-actor',
          fullName: 'M01 W3 Invoice Exporter',
          username: 'm01-w3-sal019-export-actor',
          roleId: 'm01-w3-sal019-export-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W3 Invoice Exporter',
        permissions: const <AppPermission>{
          AppPermission.salesView,
          AppPermission.salesExport,
        },
        rememberLogin: false,
      );

      final database = SqliteMigrationManager.database!;
      final before = await _saleSnapshot(database, sale.id);
      final observer = _RejectedInvoiceSharePlatform();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_salesPage(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final invoice = find.text(sale.invoiceNo);
      expect(invoice, findsOneWidget);
      await tester.tap(invoice);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final shareButton = find.text(tr.text('share_pdf'));
      expect(shareButton, findsOneWidget);

      await tester.tap(shareButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(observer.calls, 1);
      expect(observer.filename, '${sale.invoiceNo}.pdf');
      expect(String.fromCharCodes(observer.bytes!.take(5)), startsWith('%PDF-'));
      expect(find.textContaining('simulated platform share rejection'), findsOneWidget);
      expect(await _saleSnapshot(database, sale.id), before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AUD-T01C-M01-W3-SAL019-CONCURRENCY: overlapping invoice shares reach the platform as two independent requests',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w3-sal019-share-concurrent-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-SAL019-SHARE-CONCURRENT',
          name: 'M01 W3 concurrent share item',
          stock: 8,
          price: 19,
          cost: 7,
        ),
      );
      final sale = await store.commerce.createSale(
        customerName: 'M01 W3 concurrent share customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W3 concurrent share item',
            unitPrice: 19,
            quantity: 2,
          ),
        ],
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w3-sal019-concurrent-exporter',
          fullName: 'M01 W3 Concurrent Exporter',
          username: 'm01-w3-sal019-concurrent-exporter',
          roleId: 'm01-w3-sal019-concurrent-export-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W3 Concurrent Exporter',
        permissions: const <AppPermission>{
          AppPermission.salesView,
          AppPermission.salesExport,
        },
        rememberLogin: false,
      );

      final database = SqliteMigrationManager.database!;
      final before = await _saleSnapshot(database, sale.id);
      final release = Completer<void>();
      final observer = _GatedInvoiceSharePlatform(release);
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_salesPage(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final invoice = find.text(sale.invoiceNo);
      expect(invoice, findsOneWidget);
      await tester.tap(invoice);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final shareButton = find.text(tr.text('share_pdf'));
      expect(shareButton, findsOneWidget);

      await tester.tap(shareButton);
      await tester.tap(shareButton);
      for (var attempt = 0; attempt < 40 && observer.calls < 2; attempt += 1) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(observer.calls, 2);
      expect(observer.filenames, <String>[
        '${sale.invoiceNo}.pdf',
        '${sale.invoiceNo}.pdf',
      ]);
      expect(await _saleSnapshot(database, sale.id), before);

      release.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(await _saleSnapshot(database, sale.id), before);
    },
  );
}
