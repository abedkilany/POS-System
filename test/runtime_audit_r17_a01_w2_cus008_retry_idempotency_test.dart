import 'dart:async';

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
import 'package:ventio/features/customers/customers_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _Cus008ReceivablesPrintObserver extends PrintingPlatform {
  int calls = 0;
  final outcomes = <bool>[];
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
    await onLayout(format);
    return outcomes.isEmpty ? true : outcomes.removeAt(0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only customer receivables dispatch is observed.');
}

Future<void> _setCustomerReportActor(AppStore store) async {
  const permissions = <String>{
    AppPermission.customersView,
    AppPermission.customersLedgerView,
  };
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'r17-a01-w2-cus008-operator',
      fullName: 'R17 Customer Report Operator',
      username: 'r17-a01-w2-cus008-operator',
      roleId: 'r17-a01-w2-cus008-operator',
      passwordHash: '',
    ),
    currentRole: 'R17 Customer Report Operator',
    permissions: permissions,
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-R17-A01-W2-CUS008-RETRY unknown dispatch and accepted reprint require explicit choice',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateCustomer(Customer(
          id: 'r17-cus008-customer',
          name: 'R17 unpaid customer',
          phone: '555-0108',
          address: 'R17 customer report fixture',
        ));
        await _setCustomerReportActor(ready);
        return ready;
      }))!;

      final observer = _Cus008ReceivablesPrintObserver()
        ..barrier = Completer<void>()
        ..outcomes.addAll(<bool>[false, true, true]);
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(body: CustomersPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final printButton = find.byIcon(Icons.print_outlined);
      expect(printButton, findsOneWidget);
      await tester.tap(printButton);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 1);

      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byIcon(Icons.print_outlined), findsNothing);
      expect(observer.calls, 1);

      observer.barrier!.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      expect(find.text('Print status unknown'), findsOneWidget);
      expect(find.text('Print again'), findsOneWidget);
      await tester.tap(find.text('Print again'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 2);
      expect(find.text('Print status unknown'), findsNothing);

      final explicitReprint = find.text('Reprint unpaid customer accounts');
      expect(explicitReprint, findsOneWidget);
      await tester.tap(explicitReprint);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 2);
      expect(find.text('Reprint unpaid accounts?'), findsOneWidget);
      await tester.tap(find.text('Reprint'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 3);
    },
  );
}
