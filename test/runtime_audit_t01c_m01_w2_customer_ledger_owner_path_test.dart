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
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/customers/customers_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _CustomerStatementPrintObserver extends PrintingPlatform {
  int calls = 0;
  Uint8List? document;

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
    document = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only customer statement dispatch is observed.');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'customer ledger opens the persisted account rows and computed balance',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const customerId = 'm01-w2-cus006-ledger-customer';
      const customerName = 'M01 W2 CUS006 ledger customer';
      await store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: customerName,
          phone: '',
          address: '',
        ),
      );
      final now = DateTime.now().toIso8601String();
      await SqliteMigrationManager.database!.customInsert('''
        INSERT INTO account_transactions
          (id, entity_type, created_at, updated_at, deleted_at, device_id,
           sync_status, store_id, branch_id, version,
           last_modified_by_device_id, sort_index, account_type, account_id,
           account_name, transaction_date, transaction_type, reference_id,
           reference_no, debit, credit, currency, payment_method, note)
        VALUES (?, 'account_transaction', ?, ?, '', ?, 'synced', ?, ?, 1,
           ?, 1, 'customer', ?, ?, ?, 'sale', ?, ?, 125, 0, 'USD', '', ?)
        ''', variables: <Variable<Object>>[
        const Variable<String>('m01-w2-cus006-ledger-transaction'),
        Variable<String>(now),
        Variable<String>(now),
        Variable<String>(store.runtime.identity.deviceId),
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(store.runtime.identity.branchId),
        Variable<String>(store.runtime.identity.deviceId),
        const Variable<String>(customerId),
        const Variable<String>(customerName),
        Variable<String>(now),
        const Variable<String>('m01-w2-cus006-sale'),
        const Variable<String>('M01-W2-CUS006-REF'),
        const Variable<String>('fixture ledger debit'),
      ]);
      await store.accounting.refreshFromSqlite();

      const actorId = 'm01-w2-cus006-ledger-viewer';
      const grants = <AppPermission>{AppPermission.customersLedgerView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 CUS006 ledger viewer',
          username: actorId,
          roleId: 'm01-w2-cus006-ledger-viewer-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 CUS006 ledger viewer',
        permissions: grants,
        rememberLogin: false,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Scaffold(body: CustomersPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(CustomersPage)));
      final row = find.ancestor(
        of: find.text(customerName),
        matching: find.byType(ListTile),
      );
      final ledgerButton = find.descendant(
        of: row,
        matching: find.byTooltip(tr.text('account_ledger')),
      );
      expect(ledgerButton, findsOneWidget);
      await tester.tap(ledgerButton);
      await tester.pumpAndSettle();

      expect(find.text(customerName), findsWidgets);
      expect(find.text(tr.text('current_balance')), findsOneWidget);
      expect(
        find.text(formatUsdReferenceAmount(125, store.runtime.profile)),
        findsOneWidget,
      );
      expect(find.text('M01-W2-CUS006-REF'), findsOneWidget);
      expect(find.text('fixture ledger debit'), findsOneWidget);

      final observer = _CustomerStatementPrintObserver();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);
      await tester.tap(
        find.byTooltip(tr.text('print_account_statement')).last,
      );
      await tester.pumpAndSettle();
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(observer.calls, 1);
      expect(String.fromCharCodes(observer.document!), startsWith('%PDF-'));

      const restrictedId = 'm01-w2-cus006-ledger-denied';
      const restrictedGrants = <AppPermission>{AppPermission.customersView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: restrictedId,
          fullName: 'M01 W2 customer-only viewer',
          username: restrictedId,
          roleId: 'm01-w2-cus006-ledger-denied-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 customer-only viewer',
        permissions: restrictedGrants,
        rememberLogin: false,
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Scaffold(body: CustomersPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final restrictedTranslations =
          AppLocalizations.of(tester.element(find.byType(CustomersPage)));
      final restrictedRow = find.ancestor(
        of: find.text(customerName),
        matching: find.byType(ListTile),
      );
      final statementButton = find.descendant(
        of: restrictedRow,
        matching: find.byTooltip(
          restrictedTranslations.text('print_account_statement'),
        ),
      );
      expect(statementButton, findsOneWidget);
      expect(tester.widget<IconButton>(statementButton).onPressed, isNull);
      final restrictedLedgerButton = find.descendant(
        of: restrictedRow,
        matching: find.byTooltip(restrictedTranslations.text('account_ledger')),
      );
      expect(restrictedLedgerButton, findsOneWidget);
      expect(
        tester.widget<IconButton>(restrictedLedgerButton).onPressed,
        isNull,
      );
    },
  );

  testWidgets('empty customer ledger shows zero balance without transaction rows',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    const customerId = 'm01-w2-cus006-empty-ledger-customer';
    const customerName = 'M01 W2 CUS006 empty ledger customer';
    await store.commerce.addOrUpdateCustomer(
      const Customer(
        id: customerId,
        name: customerName,
        phone: '',
        address: '',
      ),
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm01-w2-cus006-empty-ledger-viewer',
        fullName: 'M01 W2 empty ledger viewer',
        username: 'm01-w2-cus006-empty-ledger-viewer',
        roleId: 'm01-w2-cus006-empty-ledger-viewer-role',
        passwordHash: '',
      ),
      currentRole: 'M01 W2 empty ledger viewer',
      permissions: const <AppPermission>{AppPermission.customersLedgerView},
      rememberLogin: false,
    );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: CustomersPage(store: store)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(CustomersPage)));
    final row = find.ancestor(
      of: find.text(customerName),
      matching: find.byType(ListTile),
    );
    final ledgerButton = find.descendant(
      of: row,
      matching: find.byTooltip(tr.text('account_ledger')),
    );
    expect(ledgerButton, findsOneWidget);
    await tester.tap(ledgerButton);
    await tester.pumpAndSettle();

    expect(find.text(tr.text('current_balance')), findsOneWidget);
    expect(
      find.text(formatUsdReferenceAmount(0, store.runtime.profile)),
      findsOneWidget,
    );
    expect(find.text(tr.text('no_account_transactions')), findsOneWidget);
    expect(
      await SqliteMigrationManager.database!.customSelect(
        "SELECT COUNT(*) AS n FROM account_transactions "
        "WHERE account_type = 'customer' AND account_id = ? AND deleted_at = ''",
        variables: const <Variable<Object>>[Variable<String>(customerId)],
      ).getSingle().then((result) => result.read<int>('n')),
      0,
    );
  });
}
