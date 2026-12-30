import 'dart:async';
import 'dart:io';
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
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/features/accounts/account_ledger_widgets.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/print_settings.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';

import 'helpers/runtime_audit_pdf_text.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;
import 'runtime_audit_t01c_m03_fixture.dart' as m03;

class _PrintResponse {
  const _PrintResponse.accepted()
      : accepted = true,
        throws = false;
  const _PrintResponse.rejected()
      : accepted = false,
        throws = false;
  const _PrintResponse.unknown()
      : accepted = false,
        throws = true;

  final bool accepted;
  final bool throws;
}

class _ControlledStatementPrinter extends PrintingPlatform {
  final responses = <_PrintResponse>[];
  final outputs = <Uint8List>[];
  int calls = 0;
  Completer<void>? entered;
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
    calls++;
    if (entered?.isCompleted == false) entered!.complete();
    final held = barrier;
    if (held != null) await held.future;
    final response = responses.removeAt(0);
    if (response.throws) throw StateError('printer outcome unknown');
    if (response.accepted) outputs.add(await onLayout(format));
    return response.accepted;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only statement layout dispatch is observed.');
}

const _profile = StoreProfile(
  name: 'CUS-007 retry store',
  phone: '',
  address: '',
  currency: 'USD',
  footerNote: '',
);

Future<PrintDispatchOutcome> _intent(String requestId) =>
    AccountStatementPdfService.printAccountStatement(
      requestId: requestId,
      accountType: 'customer',
      accountName: 'CUS-007 customer',
      transactions: const [],
      from: DateTime.utc(2037, 2, 1),
      to: DateTime.utc(2037, 2, 28, 23, 59, 59),
      profile: _profile,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('CUS-007 same intent suppresses accepted replay and retries rejection',
      () async {
    final printer = _ControlledStatementPrinter()
      ..responses.add(const _PrintResponse.accepted())
      ..entered = Completer<void>()
      ..barrier = Completer<void>();
    final previous = PrintingPlatform.instance;
    PrintingPlatform.instance = printer;
    addTearDown(() => PrintingPlatform.instance = previous);

    final first = _intent('cus007-accepted-replay');
    await printer.entered!.future;
    final overlap = _intent('cus007-accepted-replay');
    expect(printer.calls, 1);
    printer.barrier!.complete();
    expect(await first, PrintDispatchOutcome.accepted);
    expect(await overlap, PrintDispatchOutcome.accepted);
    expect(await _intent('cus007-accepted-replay'),
        PrintDispatchOutcome.accepted);
    expect(printer.calls, 1);
    expect(printer.outputs, hasLength(1));

    printer
      ..responses.add(const _PrintResponse.rejected())
      ..responses.add(const _PrintResponse.accepted());
    expect(await _intent('cus007-definite-retry'),
        PrintDispatchOutcome.rejected);
    expect(await _intent('cus007-definite-retry'),
        PrintDispatchOutcome.accepted);
    expect(printer.calls, 3);
    expect(printer.outputs, hasLength(2));
  });

  test('CUS-007 unknown result suppresses replay and fresh intent can print',
      () async {
    final printer = _ControlledStatementPrinter()
      ..responses.add(const _PrintResponse.unknown())
      ..responses.add(const _PrintResponse.accepted());
    final previous = PrintingPlatform.instance;
    PrintingPlatform.instance = printer;
    addTearDown(() => PrintingPlatform.instance = previous);

    expect(await _intent('cus007-unknown'), PrintDispatchOutcome.unknown);
    expect(await _intent('cus007-unknown'), PrintDispatchOutcome.unknown);
    expect(printer.calls, 1);
    expect(await _intent('cus007-confirmed-new-intent'),
        PrintDispatchOutcome.accepted);
    expect(printer.calls, 2);
    expect(printer.outputs, hasLength(1));
  });

  test('CUS-007 PDF generation failure is definite before print dispatch',
      () async {
    final printer = _ControlledStatementPrinter();
    final previous = PrintingPlatform.instance;
    PrintingPlatform.instance = printer;
    addTearDown(() => PrintingPlatform.instance = previous);

    await expectLater(
      PrintService.printPdf(
        context: null,
        profile: _profile,
        documentKey: PrintDocumentKeys.accountStatement,
        bytesBuilder: (_) async => throw StateError('fixture build failure'),
        name: 'CUS-007-pre-dispatch-failure',
        defaultFormat: PdfPageFormat.a4,
      ),
      throwsA(isA<StateError>()),
    );
    expect(printer.calls, 0);
  });

  testWidgets('CUS-007 unknown print asks before starting another intent',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = (await tester.runAsync(() async {
      final ready = await support.readyPhase5SqliteStore();
      await ready.commerce.addOrUpdateCustomer(Customer(
        id: 'r17-cus007-retry-customer',
        name: 'R17 retry customer',
        phone: '555-0170',
        address: 'R17 retry fixture',
      ));
      return ready;
    }))!;
    final printer = _ControlledStatementPrinter()
      ..responses.add(const _PrintResponse.unknown())
      ..responses.add(const _PrintResponse.accepted());
    final previous = PrintingPlatform.instance;
    PrintingPlatform.instance = printer;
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
              accountId: 'r17-cus007-retry-customer',
              accountName: 'R17 retry customer',
            ),
            child: const Text('Open retry customer ledger'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Open retry customer ledger'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final printTooltip = AppLocalizations.of(
      tester.element(find.text('Open retry customer ledger')),
    ).text('print_account_statement');
    await tester.tap(find.byTooltip(printTooltip));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.text('Print status is uncertain'), findsOneWidget);
    expect(printer.calls, 1);
    await tester.tap(find.text('Print another copy'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(printer.calls, 2);
    expect(printer.outputs, hasLength(1));
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets(
    'CUS-007 mounted customer statement retries, reopens, and gates unknown replay',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final directory = (await tester.runAsync(() =>
          Directory.systemTemp.createTemp('t01c-cus007-mounted-retry-')))!;
      addTearDown(() => directory.delete(recursive: true));
      final databaseFile = File('${directory.path}/business.sqlite');
      final secureStorage = <String, String>{};
      var fixture = (await tester.runAsync(() => m03.M03Fixture.open(
            file: databaseFile,
            secureStorageValues: secureStorage,
          )))!;
      const customerId = 't01c-cus007-mounted-customer';
      await tester.runAsync(() async {
        await fixture.store.commerce.addOrUpdateCustomer(Customer(
          id: customerId,
          name: 'CUS-007 Mounted Customer',
          phone: '555-0070',
          address: 'Statement retry fixture',
        ));
        await fixture.store.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: 't01c-cus007-mounted-product',
            code: 'CUS007-MOUNTED',
            name: 'CUS-007 Mounted Item',
            stock: 0,
            price: 19.95,
            cost: 8,
          ),
        );
        await fixture.store.commerce.createPurchase(
          supplierId: 't01c-cus007-supplier',
          supplierName: 'CUS-007 Supplier',
          receiveNow: true,
          paymentMethod: 'Cash',
          paymentStatus: 'paid',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: 't01c-cus007-mounted-product',
              productName: 'CUS-007 Mounted Item',
              quantity: 3,
              unitCost: 8,
            ),
          ],
        );
        await fixture.store.commerce.createSale(
          customerId: customerId,
          customerName: 'CUS-007 Mounted Customer',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <SaleItem>[
            SaleItem(
              productId: 't01c-cus007-mounted-product',
              productName: 'CUS-007 Mounted Item',
              quantity: 1,
              unitPrice: 19.95,
              unitCost: 8,
            ),
          ],
        );
      });
      final identity = fixture.store.runtime.identity;
      final printer = _ControlledStatementPrinter()
        ..responses.add(const _PrintResponse.rejected())
        ..responses.add(const _PrintResponse.accepted())
        ..responses.add(const _PrintResponse.unknown())
        ..responses.add(const _PrintResponse.accepted());
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = printer;
      addTearDown(() => PrintingPlatform.instance = previous);

      Future<void> mountLedgerEntryPoint() async {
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
                  store: fixture.store,
                  accountType: 'customer',
                  accountId: customerId,
                  accountName: 'CUS-007 Mounted Customer',
                ),
                child: const Text('Open CUS-007 mounted ledger'),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      Future<void> selectDateAndPrintStatement() async {
        final tr = AppLocalizations.of(
          tester.element(find.text('Open CUS-007 mounted ledger')),
        );
        await tester.tap(find.byTooltip(tr.text('print_account_statement')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        expect(find.byType(DateRangePickerDialog), findsOneWidget);
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      Future<void> startStatement() async {
        await tester.tap(find.text('Open CUS-007 mounted ledger'));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await selectDateAndPrintStatement();
      }

      Future<String> persistedIntentId() async {
        final rows = (await tester.runAsync(() => fixture.database.customSelect(
              "SELECT value FROM local_key_values WHERE key LIKE "
              "'print_intent_v1_%'",
            ).get()))!;
        expect(rows, hasLength(1));
        return rows.single.read<String>('value');
      }

      await mountLedgerEntryPoint();
      await startStatement();
      expect(printer.calls, 1,
          reason: 'the first adapter rejection is definite and retryable');
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(printer.calls, 2);
      expect(printer.outputs, hasLength(1));
      expect(decodeRuntimeAuditPdfText(printer.outputs.single),
          contains('CUS-007 Mounted Customer'));
      final acceptedIntentId = await persistedIntentId();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(() => m03.M03Fixture.open(
            file: databaseFile,
            secureStorageValues: secureStorage,
          )))!;
      expect(fixture.store.runtime.identity.storeId, identity.storeId);
      expect(fixture.store.runtime.identity.branchId, identity.branchId);
      expect(fixture.store.runtime.identity.deviceId, identity.deviceId);
      expect(await persistedIntentId(), acceptedIntentId);

      await mountLedgerEntryPoint();
      await startStatement();
      expect(find.text('Reprint statement?'), findsOneWidget);
      expect(printer.calls, 2,
          reason: 'accepted request replay after reopen does not redispatch');
      await tester.tap(find.text('Print another copy'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(printer.calls, 3);
      expect(find.text('Print status is uncertain'), findsOneWidget);
      final uncertainIntentId = await persistedIntentId();
      expect(uncertainIntentId, isNot(acceptedIntentId));

      // Dismissing and reopening the statement action replays the same
      // uncertain intent. The adapter must remain untouched until fresh-ID
      // confirmation is explicit.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await selectDateAndPrintStatement();
      expect(find.text('Print status is uncertain'), findsOneWidget);
      expect(printer.calls, 3);
      expect(await persistedIntentId(), uncertainIntentId);
      await tester.tap(find.text('Print another copy'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(printer.calls, 4);
      expect(printer.outputs, hasLength(2));
      expect(await persistedIntentId(), isNot(uncertainIntentId));
      expect(decodeRuntimeAuditPdfText(printer.outputs.last),
          contains('CUS-007 Mounted Customer'));
      await tester.runAsync(fixture.close);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
