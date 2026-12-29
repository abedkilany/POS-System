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
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_history_panel.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/print_settings.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _R12ReceiptPrintObserver extends PrintingPlatform {
  int calls = 0;
  final outputs = <Uint8List>[];
  final outcomes = <bool>[];
  Completer<void>? barrier;
  Object? failure;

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
    if (failure != null) throw failure!;
    final held = barrier;
    if (held != null) await held.future;
    outputs.add(await onLayout(format));
    return outcomes.isEmpty ? true : outcomes.removeAt(0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only cash receipt dispatch is observed.');
}

Future<void> _setReceiptActor(AppStore store) async {
  const permissions = <String>{
    AppPermission.customersView,
    AppPermission.customersLedgerView,
    AppPermission.customersPaymentManage,
    AppPermission.cashBoxManage,
  };
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'r12-a06-w3-csh012-operator',
      fullName: 'R12 receipt operator',
      username: 'r12-a06-w3-csh012-operator',
      roleId: 'r12-a06-w3-csh012-operator',
      passwordHash: '',
    ),
    currentRole: 'R12 receipt operator',
    permissions: permissions,
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('legacy printPdf propagates platform dispatch exceptions', () async {
    final observer = _R12ReceiptPrintObserver()
      ..failure = StateError('R17 legacy print failure');
    final previous = PrintingPlatform.instance;
    PrintingPlatform.instance = observer;
    addTearDown(() => PrintingPlatform.instance = previous);

    await expectLater(
      PrintService.printPdf(
        context: null,
        profile: StoreProfile.defaults,
        documentKey: PrintDocumentKeys.cashReceipt,
        bytes: Uint8List.fromList(<int>[37, 80, 68, 70]),
        name: 'R17 legacy print',
        defaultFormat: PdfPageFormat.a4,
      ),
      throwsStateError,
    );
    expect(observer.calls, 1);
  });

  testWidgets(
    'AUD-T01C-R17-A01-W2-CSH012-RETRY unknown dispatch asks before retry; explicit reprints remain separate',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateCustomer(Customer(
          id: 'r12-csh012-customer',
          name: 'R12 receipt customer',
          phone: '555-0106',
          address: 'R12 receipt fixture',
        ));
        await _setReceiptActor(ready);
        await AccountingService.createCashLocation(
          name: 'R12 receipt drawer',
          type: 'cash_drawer',
          code: 'R12-CSH012-DRAWER',
          isDefault: false,
          storeId: ready.runtime.identity.storeId,
          branchId: ready.runtime.identity.branchId,
          deviceId: ready.sync.deviceId,
          createdBy: 'R12 receipt operator',
        );
        final location = await SqliteMigrationManager.database!.customSelect(
          "SELECT id FROM cash_locations "
          "WHERE code = 'R12-CSH012-DRAWER' AND deleted_at = ''",
        ).getSingle();
        final locationId = location.read<String>('id');
        await AccountingService.openCashDrawer(
          authorization: ready,
          drawerNo: 'R12-CSH012',
          openingBalance: 0,
          cashLocationId: locationId,
          openedBy: 'R12 receipt operator',
          openedByUserId: ready.security.activeUser!.id,
          storeId: ready.runtime.identity.storeId,
          branchId: ready.runtime.identity.branchId,
          deviceId: ready.sync.deviceId,
        );
        await ready.accounting.settleAccountPayment(
          accountType: 'customer',
          accountId: 'r12-csh012-customer',
          accountName: 'R12 receipt customer',
          amount: 7.5,
          paymentMethod: 'Cash',
          referenceNo: 'R12-CSH012-RECEIPT',
          notes: 'R12 receipt print fixture',
          idempotencyKey: 'r12-csh012-payment',
        );
        final session = await SqliteMigrationManager.database!.customSelect(
          "SELECT id FROM cash_drawer_sessions "
          "WHERE cash_location_id = ? AND status = 'open'",
          variables: <Variable<Object>>[Variable<String>(locationId)],
        ).getSingle();
        return (ready, locationId, session.read<String>('id'));
      }))!;

      final observer = _R12ReceiptPrintObserver()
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
        home: Scaffold(
          body: CashHistoryPanel(
            store: store.$1,
            cashLocationId: store.$2,
            currentSessionId: store.$3,
            refreshKey: 0,
          ),
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('R12-CSH012-RECEIPT'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final receiptButton = find.widgetWithText(TextButton, 'Print receipt');
      expect(receiptButton, findsOneWidget);
      await tester.tap(receiptButton);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      await tester.tap(receiptButton);
      await tester.pump(const Duration(milliseconds: 100));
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

      final explicitReprint =
          find.widgetWithText(TextButton, 'Reprint receipt');
      expect(explicitReprint, findsOneWidget);
      await tester.tap(explicitReprint);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 2);
      expect(find.text('Reprint receipt?'), findsOneWidget);
      await tester.tap(find.text('Reprint'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 3);
      expect(observer.outputs, hasLength(3));
      expect(observer.outputs.every((bytes) =>
          String.fromCharCodes(bytes.take(5)) == '%PDF-'), isTrue);

      final ledger = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect('''
            SELECT COUNT(*) AS row_count, COALESCE(SUM(amount), 0) AS total
            FROM cash_ledger_transactions
            WHERE party_id = 'r12-csh012-customer'
              AND type = 'receipt' AND deleted_at = ''
          ''').getSingle());
      expect(ledger!.read<int>('row_count'), 1);
      expect(ledger.read<double>('total'), 7.5);
    },
  );
}
