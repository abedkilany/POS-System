import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/reports/reports_page.dart';
import 'package:ventio/features/reports/reports_snapshot_service.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

// printing 5.15.0 does not export PrintingPlatform. This local subclass stays
// at the package's authorized platform boundary and captures layout bytes
// without invoking a native printer or platform channel.
class _CapturedPrint {
  String? name;
  PdfPageFormat? format;
  final bytes = Completer<Uint8List>();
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
    capture.name = name;
    capture.format = format;
    capture.bytes.complete(await onLayout(format));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only PDF layout is observed by this fixture.');
}

Future<void> _setReportActor(AppStore store, {required bool allowed}) async {
  final grants = allowed ? <String>{AppPermission.reportsView} : <String>{};
  final actorId = allowed ? 'm01-w1-reports-viewer' : 'm01-w1-reports-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-reports-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: 'M01 W1 reports fixture',
    permissions: grants,
    rememberLogin: false,
  );
}

Future<void> _mountReportPage(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en'), Locale('ar')],
    home: ReportsPage(store: store),
  ));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'operational summary print captures a PDF for an authorized report viewer',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await _setReportActor(ready, allowed: true);
        return ready;
      }))!;
      final emptySummary = (await tester.runAsync(() =>
          const ReportsSnapshotService().summaryFor(
            store,
            now: DateTime.now().toLocal(),
          )))!;
      expect(emptySummary['todaySales'], 0);
      expect(emptySummary['monthSales'], 0);
      expect(emptySummary['monthPurchases'], 0);
      expect(emptySummary['totalExpenses'], 0);
      expect(emptySummary['netProfit'], 0);
      expect(emptySummary['todayCashIn'], 0);
      expect(emptySummary['todayCashOut'], 0);
      final observer = _CapturedPrint();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = _PrintOutputObserver(observer);
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await _mountReportPage(tester, store);
      final tr = AppLocalizations.of(tester.element(find.byType(ReportsPage)));
      final print = find.ancestor(
        of: find.text(tr.text('print')),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      );
      expect(print, findsOneWidget);
      expect(store.security.canViewReports, isTrue);
      final bytes = await tester.runAsync(() async {
        await tester.tap(print);
        return observer.bytes.future.timeout(const Duration(seconds: 10));
      });
      await tester.pumpAndSettle();

      expect(observer.name, tr.text('reports'));
      expect(observer.format?.width, PdfPageFormat.a4.width);
      expect(observer.format?.height, PdfPageFormat.a4.height);
      expect(bytes, isNotNull);
      final pdf = String.fromCharCodes(bytes!);
      expect(pdf, startsWith('%PDF-'));
      expect(pdf.trimRight(), endsWith('%%EOF'));

      await tester.runAsync(() => _setReportActor(store, allowed: false));
      await _mountReportPage(tester, store);
      expect(store.security.canViewReports, isFalse);
      expect(print, findsNothing);
      expect(find.text(tr.text('no_access_reports')), findsOneWidget);
    },
  );

  testWidgets(
    'operational summary print carries fixture-derived sale and profit totals',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        const productId = 'm01-w1-operational-report-product';
        await ready.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: productId,
            code: 'M01-W1-OP-REPORT',
            name: 'M01 W1 report product',
            stock: 0,
            price: 10,
            cost: 4,
          ),
        );
        await ready.commerce.createPurchase(
          supplierId: 'm01-w1-operational-report-supplier',
          supplierName: 'M01 W1 report supplier',
          receiveNow: true,
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: productId,
              productName: 'M01 W1 report product',
              quantity: 5,
              unitCost: 4,
            ),
          ],
        );
        final sale = await ready.commerce.createSale(
          customerId: 'm01-w1-operational-report-customer',
          customerName: 'M01 W1 report customer',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <SaleItem>[
            SaleItem(
              productId: productId,
              productName: 'M01 W1 report product',
              quantity: 2,
              unitPrice: 10,
            ),
          ],
        );
        await _setReportActor(ready, allowed: true);
        return (store: ready, saleDate: sale.date);
      });
      final setup = store!;
      final summary = await tester.runAsync(() =>
          const ReportsSnapshotService().summaryFor(
            setup.store,
            now: setup.saleDate.toLocal(),
          ));
      expect(summary?['todaySales'], 20);
      expect(summary?['monthSales'], 20);
      expect(summary?['monthPurchases'], 20);
      expect(summary?['netProfit'], 12);
      final topProducts = summary?['topProductLines'] as List<Object?>;
      expect(topProducts.single, <String, Object?>{
        'key': 'M01 W1 report product',
        'value': 2.0,
      });

      final observer = _CapturedPrint();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = _PrintOutputObserver(observer);
      addTearDown(() => PrintingPlatform.instance = previousPlatform);
      await _mountReportPage(tester, setup.store);
      final tr = AppLocalizations.of(tester.element(find.byType(ReportsPage)));
      final print = find.ancestor(
        of: find.text(tr.text('print')),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      );
      expect(print, findsOneWidget);
      final bytes = await tester.runAsync(() async {
        await tester.tap(print);
        return observer.bytes.future.timeout(const Duration(seconds: 10));
      });
      await tester.pumpAndSettle();
      expect(observer.name, tr.text('reports'));
      expect(bytes, isNotNull);
      expect(String.fromCharCodes(bytes!), startsWith('%PDF-'));
    },
  );

}
