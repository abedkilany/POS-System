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
import 'package:ventio/features/accounts/account_ledger_widgets.dart';
import 'package:ventio/models/customer.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _R12StatementPrintObserver extends PrintingPlatform {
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
      throw UnsupportedError('Only account statement dispatch is observed.');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'CUS-007 statement suppresses overlapping requests and allows explicit reprint',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateCustomer(Customer(
          id: 'r12-cus007-customer',
          name: 'R12 statement customer',
          phone: '555-0107',
          address: 'R12 statement fixture',
        ));
        await ready.accounting.settleAccountPayment(
          accountType: 'customer',
          accountId: 'r12-cus007-customer',
          accountName: 'R12 statement customer',
          amount: 7.5,
          paymentMethod: 'Bank Transfer',
          referenceNo: 'R12-CUS007-PAYMENT',
          notes: 'R12 customer statement fixture',
          idempotencyKey: 'r12-cus007-payment',
          date: DateTime.now(),
        );
        return ready;
      }))!;

      final observer = _R12StatementPrintObserver()
        ..barrier = Completer<void>();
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
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showAccountLedgerSheet(
                context: context,
                store: store,
                accountType: 'customer',
                accountId: 'r12-cus007-customer',
                accountName: 'R12 statement customer',
              ),
              child: const Text('Open customer ledger'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Open customer ledger'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final printTooltip = AppLocalizations.of(
        tester.element(find.text('Open customer ledger')),
      ).text('print_account_statement');
      final statementButton = find.byTooltip(printTooltip);
      expect(statementButton, findsOneWidget);

      await tester.tap(statementButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Done'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);

      await tester.tap(statementButton);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      expect(find.text('Done'), findsNothing);

      observer.barrier!.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);

      await tester.tap(statementButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Done'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 2);
      expect(observer.outputs, hasLength(2));
      expect(observer.outputs.every((bytes) =>
          String.fromCharCodes(bytes.take(5)) == '%PDF-'), isTrue);

      final ledger = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect('''
            SELECT COUNT(*) AS row_count,
              COALESCE(SUM(debit), 0) AS total_debit,
              COALESCE(SUM(credit), 0) AS total_credit
            FROM account_transactions
            WHERE account_type = 'customer'
              AND account_id = 'r12-cus007-customer'
              AND deleted_at = ''
          ''').getSingle());
      expect(ledger!.read<int>('row_count'), 1);
      expect(ledger.read<double>('total_debit'), 0);
      expect(ledger.read<double>('total_credit'), 7.5);
      expect(
        store.accounting.accountBalance('customer', 'r12-cus007-customer'),
        -7.5,
      );
    },
  );
}
