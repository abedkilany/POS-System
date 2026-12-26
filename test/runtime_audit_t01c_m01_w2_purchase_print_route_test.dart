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
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _PurchasePrintObserver extends PrintingPlatform {
  int calls = 0;
  String? name;
  Uint8List? document;
  bool fail = false;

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
    this.name = name;
    if (fail) throw StateError('printer disconnected');
    document = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only purchase invoice print dispatch is observed.');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('purchase detail print action dispatches its invoice PDF',
      (tester) async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(() async {
      await store.runtime.prepareForShutdown();
      store.dispose();
    });
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'm01-w2-print-product',
        code: 'M01-W2-PRINT',
        name: 'M01 W2 print product',
        stock: 0,
        price: 9,
        cost: 7,
      ),
    );
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: 'm01-w2-print-supplier',
        name: 'M01 W2 print supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    final purchase = await store.commerce.createPurchase(
      supplierId: 'm01-w2-print-supplier',
      supplierName: 'M01 W2 print supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: 'm01-w2-print-product',
          productName: 'M01 W2 print product',
          quantity: 2,
          unitCost: 7,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    final observer = _PurchasePrintObserver();
    final previousPlatform = PrintingPlatform.instance;
    PrintingPlatform.instance = observer;
    addTearDown(() => PrintingPlatform.instance = previousPlatform);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
    await tester.tap(find.textContaining(purchase.purchaseNo).first);
    await tester.pumpAndSettle();
    final printButton = find.text(tr.text('print_invoice')).last;
    await tester.tap(printButton);
    await tester.pumpAndSettle();

    expect(observer.calls, 1);
    expect(observer.name, purchase.purchaseNo);
    expect(observer.document, isNotNull);
    expect(String.fromCharCodes(observer.document!), startsWith('%PDF-'));
    expect(observer.document!.length, greaterThan(1000));
    expect(await store.commerce.reloadPurchaseFromSqlite(purchase.id), isNotNull);
    final persistedLine = await SqliteMigrationManager.database!.customSelect(
      'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    expect(persistedLine.read<double>('quantity'), 2);
    expect(persistedLine.read<double>('unit_cost'), 7);

    observer.fail = true;
    await tester.tap(printButton);
    await tester.pumpAndSettle();
    expect(find.textContaining('printer disconnected'), findsOneWidget);
    expect(await store.commerce.reloadPurchaseFromSqlite(purchase.id), isNotNull);
  });
}
