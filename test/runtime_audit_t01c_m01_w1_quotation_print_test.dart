import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart';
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
import 'package:ventio/features/sales/quotations_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _CapturedPrint {
  String? name;
  PdfPageFormat? format;
  int calls = 0;
  final bytes = Completer<Uint8List>();
  final secondBytes = Completer<Uint8List>();
  final fourthBytes = Completer<Uint8List>();
}

class _PrintOutputObserver extends PrintingPlatform {
  _PrintOutputObserver(this.capture);

  final _CapturedPrint capture;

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
    capture.calls += 1;
    capture.name = name;
    capture.format = format;
    final bytes = await onLayout(format);
    if (!capture.bytes.isCompleted) capture.bytes.complete(bytes);
    if (capture.calls == 2 && !capture.secondBytes.isCompleted) {
      capture.secondBytes.complete(bytes);
    }
    if (capture.calls == 4 && !capture.fourthBytes.isCompleted) {
      capture.fourthBytes.complete(bytes);
    }
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only PDF layout is observed by this fixture.');
}

Widget _wrapQuotationsPage(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: child,
    );

Future<void> _setQuotationActor(AppStore store, {required bool allowed}) async {
  final grants = allowed ? <String>{AppPermission.quotationsManage} : <String>{};
  final actorId = allowed ? 'm01-w1-quotation-printer' : 'm01-w1-no-quotation-access';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-quotation-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: 'M01 W1 quotation fixture',
    permissions: grants,
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'quotation print sends the persisted quotation to a captured PDF output',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final setup = (await tester.runAsync(() async {
        final store = await support.readyPhase5SqliteStore();
        await store.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: 'm01-w1-quotation-print-product',
            code: 'M01-W1-QUOTE-PRINT',
            name: 'M01 W1 printed quotation product',
            stock: 3,
            price: 14,
            cost: 6,
          ),
        );
        final quotation = await store.commerce.createSaleQuotation(
          customerId: 'm01-w1-quotation-print-customer',
          customerName: 'M01 W1 quotation print customer',
          items: const <SaleItem>[
            SaleItem(
              productId: 'm01-w1-quotation-print-product',
              productName: 'M01 W1 printed quotation product',
              quantity: 2,
              unitPrice: 14,
            ),
          ],
          discount: 3,
          invoiceCurrency: 'USD',
          note: 'M01 W1 quotation print fixture',
        );
        await _setQuotationActor(store, allowed: true);
        final rows = await SqliteMigrationManager.database!.customSelect(
          'SELECT id, quotation_no, customer_name, status, note '
          'FROM sale_quotations WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(quotation.id)],
        ).get();
        final items = await SqliteMigrationManager.database!.customSelect(
          'SELECT sale_quotation_id, product_name, quantity, unit_price '
          'FROM sale_quotation_items WHERE sale_quotation_id = ?',
          variables: <Variable<Object>>[Variable<String>(quotation.id)],
        ).get();
        return (store: store, quotation: quotation, rows: rows, items: items);
      }))!;
      expect(setup.rows, hasLength(1));
      expect(setup.rows.single.read<String>('id'), setup.quotation.id);
      expect(setup.rows.single.read<String>('quotation_no'),
          setup.quotation.quotationNo);
      expect(setup.rows.single.read<String>('customer_name'),
          'M01 W1 quotation print customer');
      expect(setup.rows.single.read<String>('status'), 'Draft');
      expect(setup.rows.single.read<String>('note'),
          'M01 W1 quotation print fixture');
      expect(setup.items, hasLength(1));
      expect(setup.items.single.read<String>('sale_quotation_id'),
          setup.quotation.id);
      expect(setup.items.single.read<String>('product_name'),
          'M01 W1 printed quotation product');
      expect(setup.items.single.read<double>('quantity'), 2);
      expect(setup.items.single.read<double>('unit_price'), 14);

      final observer = _CapturedPrint();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = _PrintOutputObserver(observer);
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.pumpWidget(
        _wrapQuotationsPage(QuotationsPage(store: setup.store)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(QuotationsPage)));
      expect(setup.store.security.canViewQuotations, isTrue);
      final print = find.byTooltip(tr.text('print'));
      expect(print, findsOneWidget);
      final bytes = await tester.runAsync(() async {
        await tester.tap(print);
        return observer.bytes.future.timeout(const Duration(seconds: 10));
      });
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.name,
          '${tr.text('quotations')} ${setup.quotation.quotationNo}');
      expect(observer.format?.width, PdfPageFormat.a4.width);
      expect(observer.format?.height, PdfPageFormat.a4.height);
      expect(bytes, isNotNull);
      final pdf = String.fromCharCodes(bytes!);
      expect(pdf, startsWith('%PDF-'));
      expect(pdf.trimRight(), endsWith('%%EOF'));

      await tester.tap(print);
      final replayedBytes = await tester.runAsync(
        () => observer.secondBytes.future.timeout(const Duration(seconds: 10)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 2);
      expect(observer.name,
          '${tr.text('quotations')} ${setup.quotation.quotationNo}');
      expect(String.fromCharCodes(replayedBytes), startsWith('%PDF-'));
      expect(String.fromCharCodes(replayedBytes).trimRight(), endsWith('%%EOF'));

      final printButton = find.ancestor(
        of: print,
        matching: find.byType(IconButton),
      );
      final printAgain = tester.widget<IconButton>(printButton.first).onPressed!;
      await tester.runAsync(() async {
        printAgain();
        printAgain();
        await observer.fourthBytes.future.timeout(const Duration(seconds: 10));
      });
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 4);
      expect(observer.name,
          '${tr.text('quotations')} ${setup.quotation.quotationNo}');

      await tester.runAsync(() => _setQuotationActor(setup.store, allowed: false));
      await tester.pumpWidget(
        _wrapQuotationsPage(QuotationsPage(store: setup.store)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(setup.store.security.canViewQuotations, isFalse);
      expect(find.byTooltip(tr.text('print')), findsNothing);
      expect(find.text(tr.text('no_access_quotation_records')), findsOneWidget);
    },
  );
}
