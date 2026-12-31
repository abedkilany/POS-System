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
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/features/customers/customers_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _ReceiptPrintObserver extends PrintingPlatform {
  int calls = 0;
  final output = Completer<Uint8List>();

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
    final bytes = await onLayout(format);
    if (!output.isCompleted) output.complete(bytes);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only receipt print dispatch is observed.');
}

Future<void> _setCashHistoryActor(AppStore store, {required bool allowed}) async {
  final grants = allowed ? <String>{AppPermission.cashBoxView} : <String>{};
  final actorId = allowed
      ? 'm01-w1-aux071-cash-history-viewer'
      : 'm01-w1-aux071-cash-history-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-aux071-cash-history-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: actorId,
    permissions: grants,
    rememberLogin: false,
  );
}

Future<void> _setCustomerLedgerActor(AppStore store,
    {required bool canViewLedger}) async {
  final grants = <String>{AppPermission.customersView};
  if (canViewLedger) grants.add(AppPermission.customersLedgerView);
  final actorId = canViewLedger
      ? 'm01-w1-aux071-customer-ledger-viewer'
      : 'm01-w1-aux071-customer-ledger-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-aux071-customer-ledger-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: actorId,
    permissions: grants,
    rememberLogin: false,
  );
}

Future<void> _mountMainShell(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en'), Locale('ar')],
    home: MainShell(
      onLocaleChanged: (_) {},
      onThemeModeChanged: (_) {},
      themeMode: ThemeMode.light,
      store: store,
    ),
  ));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Widget _wrapCustomersPage(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

Future<int> _legacyLedgerRows({
  String referenceId = 'm01-w1-aux071-source-row',
}) async {
  final result = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS row_count FROM cash_ledger_transactions '
    'WHERE reference_id = ?',
    variables: <Variable<Object>>[Variable<String>(referenceId)],
  ).getSingle();
  return result.read<int>('row_count');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'cash history access gate prevents legacy ledger materialization for a denied actor',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        final db = SqliteMigrationManager.database!;
        final now = DateTime.now().toUtc().toIso8601String();
        final deviceId = ready.runtime.identity.deviceId;
        final branchId = ready.runtime.identity.branchId;
        await db.customInsert('''
          INSERT INTO cash_locations
            (id, code, name, type, account_id, current_balance, created_at,
             updated_at, store_id, branch_id, device_id)
          VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 40, ?, ?, ?, ?, ?)
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-aux071-location'),
          const Variable<String>('M01-W1-AUX071'),
          const Variable<String>('M01 W1 AUX071 drawer'),
          Variable<String>(now),
          Variable<String>(now),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
        ]);
        await db.customInsert('''
          INSERT INTO account_transactions
            (id, entity_type, created_at, updated_at, deleted_at, device_id,
             sync_status, store_id, branch_id, version,
             last_modified_by_device_id, sort_index, account_type, account_id,
             account_name, transaction_date, transaction_type, reference_id,
             reference_no, debit, credit, currency, payment_method, note)
          VALUES (?, 'account_transaction', ?, ?, '', ?, 'synced', ?, ?, 1,
             ?, 1, 'customer', 'm01-w1-aux071-customer', 'M01 W1 customer',
             ?, 'paymentReceived', 'm01-w1-aux071-legacy-account-transaction',
             'M01-W1-AUX071-LEGACY', 0, 9.99, 'USD', 'Cash', 'legacy receipt')
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-aux071-source-row'),
          Variable<String>(now),
          Variable<String>(now),
          Variable<String>(deviceId),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
          Variable<String>(now),
        ]);
        await _setCashHistoryActor(ready, allowed: false);
        return ready;
      }))!;

      await _mountMainShell(tester, store);
      expect(store.security.canViewCashBox, isFalse);
      expect(find.byType(CashPage), findsNothing);
      expect(await tester.runAsync(_legacyLedgerRows), 0);

      await tester.runAsync(() => _setCashHistoryActor(store, allowed: true));
      await _mountMainShell(tester, store);
      expect(store.security.canViewCashBox, isTrue);
      final tr = AppLocalizations.of(tester.element(find.byType(MainShell)));
      final cashBox = find.text(tr.text('cash_box'));
      expect(cashBox, findsOneWidget);
      await tester.tap(cashBox);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(CashPage), findsOneWidget);
      expect(await tester.runAsync(_legacyLedgerRows), 1);

      final persisted = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect('''
            SELECT clt.amount, clt.direction, clt.reference_id,
                   cl.current_balance
            FROM cash_ledger_transactions clt
            JOIN cash_locations cl ON cl.id = clt.cash_location_id
            WHERE clt.reference_id = 'm01-w1-aux071-source-row'
          ''').getSingle());
      expect(persisted, isNotNull);
      expect(persisted!.read<double>('amount'), 9.99);
      expect(persisted.read<String>('direction'), 'in');
      expect(
        persisted.read<String>('reference_id'),
        'm01-w1-aux071-source-row',
      );
      expect(persisted.read<double>('current_balance'), 40);
    },
  );

  testWidgets(
    'customer ledger permission gates receipt lookup backfill and printing',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        const customerId = 'm01-w1-aux071-account-customer';
        await ready.commerce.addOrUpdateCustomer(
          const Customer(
            id: customerId,
            name: 'M01 W1 AUX071 customer',
            phone: '555-0171',
            address: 'AUX071 address',
          ),
        );
        final db = SqliteMigrationManager.database!;
        final now = DateTime.now().toUtc().toIso8601String();
        final deviceId = ready.runtime.identity.deviceId;
        final branchId = ready.runtime.identity.branchId;
        await db.customInsert('''
          INSERT INTO cash_locations
            (id, code, name, type, account_id, current_balance, created_at,
             updated_at, store_id, branch_id, device_id)
          VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 40, ?, ?, ?, ?, ?)
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-aux071-account-location'),
          const Variable<String>('M01-W1-AUX071-ACCOUNT'),
          const Variable<String>('M01 W1 AUX071 account drawer'),
          Variable<String>(now),
          Variable<String>(now),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
        ]);
        await db.customInsert('''
          INSERT INTO account_transactions
            (id, entity_type, created_at, updated_at, deleted_at, device_id,
             sync_status, store_id, branch_id, version,
             last_modified_by_device_id, sort_index, account_type, account_id,
             account_name, transaction_date, transaction_type, reference_id,
             reference_no, debit, credit, currency, payment_method, note)
          VALUES (?, 'account_transaction', ?, ?, '', ?, 'synced', ?, ?, 1,
             ?, 1, 'customer', ?, 'M01 W1 AUX071 customer', ?,
             'paymentReceived', '', 'M01-W1-AUX071-ACCOUNT-RECEIPT',
             0, 9.99, 'USD', 'Cash', 'legacy receipt lookup')
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-aux071-account-transaction'),
          Variable<String>(now),
          Variable<String>(now),
          Variable<String>(deviceId),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
          const Variable<String>(customerId),
          Variable<String>(now),
        ]);
        await ready.accounting.refreshFromSqlite();
        await _setCustomerLedgerActor(ready, canViewLedger: false);
        return ready;
      }))!;

      await tester.pumpWidget(
        _wrapCustomersPage(CustomersPage(store: store)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(CustomersPage)));
      final customerRow = find.ancestor(
        of: find.text('M01 W1 AUX071 customer'),
        matching: find.byType(ListTile),
      );
      expect(customerRow, findsOneWidget);
      final ledgerButton = find.descendant(
        of: customerRow,
        matching: find.byTooltip(tr.text('account_ledger')),
      );
      expect(ledgerButton, findsOneWidget);
      expect(tester.widget<IconButton>(ledgerButton).onPressed, isNull);
      expect(await tester.runAsync(_legacyLedgerRows), 0);

      await tester.runAsync(
          () => _setCustomerLedgerActor(store, canViewLedger: true));
      await tester.pumpWidget(
        _wrapCustomersPage(CustomersPage(store: store)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final allowedRow = find.ancestor(
        of: find.text('M01 W1 AUX071 customer'),
        matching: find.byType(ListTile),
      );
      final allowedLedgerButton = find.descendant(
        of: allowedRow,
        matching: find.byTooltip(tr.text('account_ledger')),
      );
      expect(allowedLedgerButton, findsOneWidget);
      expect(tester.widget<IconButton>(allowedLedgerButton).onPressed,
          isNotNull);
      await tester.tap(allowedLedgerButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final receiptButton = find.byTooltip('Print receipt');
      expect(receiptButton, findsOneWidget);

      final observer = _ReceiptPrintObserver();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);
      await tester.tap(receiptButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final bytes = await tester.runAsync(
        () => observer.output.future.timeout(const Duration(seconds: 10)),
      );
      expect(observer.calls, 1);
      expect(String.fromCharCodes(bytes!), startsWith('%PDF-'));
      expect(
        await tester.runAsync(() => _legacyLedgerRows(
              referenceId: 'm01-w1-aux071-account-transaction',
            )),
        1,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cash history materialization remains stable after SQLite reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        final db = SqliteMigrationManager.database!;
        final now = DateTime.now().toUtc().toIso8601String();
        final deviceId = ready.runtime.identity.deviceId;
        final branchId = ready.runtime.identity.branchId;
        await db.customInsert('''
          INSERT INTO cash_locations
            (id, code, name, type, account_id, current_balance, created_at,
             updated_at, store_id, branch_id, device_id)
          VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 40, ?, ?, ?, ?, ?)
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-aux071-restart-location'),
          const Variable<String>('M01-W1-AUX071-RESTART'),
          const Variable<String>('M01 W1 AUX071 restart drawer'),
          Variable<String>(now),
          Variable<String>(now),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
        ]);
        await db.customInsert('''
          INSERT INTO account_transactions
            (id, entity_type, created_at, updated_at, deleted_at, device_id,
             sync_status, store_id, branch_id, version,
             last_modified_by_device_id, sort_index, account_type, account_id,
             account_name, transaction_date, transaction_type, reference_id,
             reference_no, debit, credit, currency, payment_method, note)
          VALUES (?, 'account_transaction', ?, ?, '', ?, 'synced', ?, ?, 1,
             ?, 1, 'customer', 'm01-w1-aux071-restart-customer',
             'M01 W1 restart customer', ?, 'paymentReceived',
             'm01-w1-aux071-restart-source', 'M01-W1-AUX071-RESTART-RECEIPT',
             0, 14.25, 'USD', 'Cash', 'restart materialization')
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-aux071-restart-account-row'),
          Variable<String>(now),
          Variable<String>(now),
          Variable<String>(deviceId),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
          Variable<String>(now),
        ]);
        await _setCashHistoryActor(ready, allowed: true);
        return ready;
      });
      expect(store, isNotNull);

      await _mountMainShell(tester, store!);
      final tr = AppLocalizations.of(tester.element(find.byType(MainShell)));
      await tester.tap(find.text(tr.text('cash_box')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(CashPage), findsOneWidget);
      final beforeRestart = await tester.runAsync(() async {
        final rows = await SqliteMigrationManager.database!.customSelect('''
          SELECT id, amount, direction, reference_id
          FROM cash_ledger_transactions
          WHERE reference_id = 'm01-w1-aux071-restart-source'
        ''').get();
        final location = await SqliteMigrationManager.database!.customSelect('''
          SELECT current_balance FROM cash_locations
          WHERE id = 'm01-w1-aux071-restart-location'
        ''').getSingle();
        return (rows: rows, balance: location.read<double>('current_balance'));
      });
      expect(beforeRestart!.rows, hasLength(1));
      final originalRow = beforeRestart.rows.single;
      expect(originalRow.read<double>('amount'), 14.25);
      expect(originalRow.read<String>('direction'), 'in');
      expect(originalRow.read<String>('reference_id'),
          'm01-w1-aux071-restart-source');
      expect(beforeRestart.balance, 40);

      await tester.pumpWidget(const SizedBox.shrink());
      final reopened = await tester.runAsync(() async {
        await support.shutdownPhase5SqliteStoreForTesting();
        final foundation =
            await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
        expect(foundation.sqliteFoundationReady, isTrue);
        final reopenedDatabase = SqliteMigrationManager.database!;
        await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
        await LocalDatabaseService.initialize();
        final next = AppStore();
        addTearDown(() async {
          await next.runtime.prepareForShutdown();
          next.dispose();
        });
        await next.runtime.initialize();
        await _setCashHistoryActor(next, allowed: true);
        return next;
      });
      expect(reopened, isNotNull);
      await _mountMainShell(tester, reopened!);
      final reopenedTr =
          AppLocalizations.of(tester.element(find.byType(MainShell)));
      await tester.tap(find.text(reopenedTr.text('cash_box')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final afterRestart = await tester.runAsync(() async {
        final rows = await SqliteMigrationManager.database!.customSelect('''
          SELECT id, amount, direction, reference_id
          FROM cash_ledger_transactions
          WHERE reference_id = 'm01-w1-aux071-restart-source'
        ''').get();
        final location = await SqliteMigrationManager.database!.customSelect('''
          SELECT current_balance FROM cash_locations
          WHERE id = 'm01-w1-aux071-restart-location'
        ''').getSingle();
        return (rows: rows, balance: location.read<double>('current_balance'));
      });
      expect(afterRestart!.rows, hasLength(1));
      final persistedRow = afterRestart.rows.single;
      expect(persistedRow.read<String>('id'), originalRow.read<String>('id'));
      expect(persistedRow.read<double>('amount'), 14.25);
      expect(persistedRow.read<String>('direction'), 'in');
      expect(persistedRow.read<String>('reference_id'),
          'm01-w1-aux071-restart-source');
      expect(afterRestart.balance, 40);
    },
  );

  testWidgets(
    'zero-value legacy account transaction is not materialized as cash history',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        final db = SqliteMigrationManager.database!;
        final now = DateTime.now().toUtc().toIso8601String();
        final deviceId = ready.runtime.identity.deviceId;
        final branchId = ready.runtime.identity.branchId;
        await db.customInsert('''
          INSERT INTO cash_locations
            (id, code, name, type, account_id, current_balance, created_at,
             updated_at, store_id, branch_id, device_id)
          VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 40, ?, ?, ?, ?, ?)
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-aux071-zero-location'),
          const Variable<String>('M01-W1-AUX071-ZERO'),
          const Variable<String>('M01 W1 AUX071 zero drawer'),
          Variable<String>(now),
          Variable<String>(now),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
        ]);
        await db.customInsert('''
          INSERT INTO account_transactions
            (id, entity_type, created_at, updated_at, deleted_at, device_id,
             sync_status, store_id, branch_id, version,
             last_modified_by_device_id, sort_index, account_type, account_id,
             account_name, transaction_date, transaction_type, reference_id,
             reference_no, debit, credit, currency, payment_method, note)
          VALUES (?, 'account_transaction', ?, ?, '', ?, 'synced', ?, ?, 1,
             ?, 1, 'customer', 'm01-w1-aux071-zero-customer',
             'M01 W1 zero receipt customer', ?, 'paymentReceived',
             'm01-w1-aux071-zero-source', 'M01-W1-AUX071-ZERO-RECEIPT',
             0, 0, 'USD', 'Cash', 'zero legacy amount boundary')
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-aux071-zero-account-row'),
          Variable<String>(now),
          Variable<String>(now),
          Variable<String>(deviceId),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
          Variable<String>(now),
        ]);
        await _setCashHistoryActor(ready, allowed: true);
        return ready;
      }))!;

      await _mountMainShell(tester, store);
      final tr = AppLocalizations.of(tester.element(find.byType(MainShell)));
      await tester.tap(find.text(tr.text('cash_box')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(CashPage), findsOneWidget);
      final counts = await tester.runAsync(() async {
        final database = SqliteMigrationManager.database!;
        final source = await database.customSelect('''
          SELECT COUNT(*) AS row_count FROM account_transactions
          WHERE id = 'm01-w1-aux071-zero-account-row'
        ''').getSingle();
        final materialized = await database.customSelect('''
          SELECT COUNT(*) AS row_count FROM cash_ledger_transactions
          WHERE reference_type = 'legacy_account_transaction'
            AND reference_id = 'm01-w1-aux071-zero-source'
        ''').getSingle();
        return (
          source: source.read<int>('row_count'),
          materialized: materialized.read<int>('row_count'),
        );
      });
      expect(counts!.source, 1);
      expect(counts.materialized, 0);
    },
  );

  test(
    'AUX-071.calculation cross_module retry_idempotency legacy movements materialize with exact durable values',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final now = DateTime.now().toUtc().toIso8601String();
      final deviceId = store.runtime.identity.deviceId;
      final branchId = store.runtime.identity.branchId;
      final storeId = store.runtime.identity.storeId;
      await db.customInsert('''
        INSERT INTO account_transactions
          (id, entity_type, created_at, updated_at, deleted_at, device_id,
           sync_status, store_id, branch_id, version,
           last_modified_by_device_id, sort_index, account_type, account_id,
           account_name, transaction_date, transaction_type, reference_id,
           reference_no, debit, credit, currency, payment_method, note)
        VALUES (?, 'account_transaction', ?, ?, '', ?, 'synced', ?, ?, 1,
           ?, 1, 'customer', 'm01-w1-aux071-calc-customer',
           'M01 W1 materialized customer', ?, 'paymentReceived', ?,
           'M01-W1-LEGACY-RECEIPT', 0, 19.37, 'USD', 'Cash', 'receipt')
        ''', variables: <Variable<Object>>[
        const Variable<String>('m01-w1-aux071-calc-receipt'),
        Variable<String>(now),
        Variable<String>(now),
        Variable<String>(deviceId),
        Variable<String>(storeId),
        Variable<String>(branchId),
        Variable<String>(deviceId),
        Variable<String>(now),
        const Variable<String>('m01-w1-aux071-calc-receipt'),
      ]);
      await db.customInsert('''
        INSERT INTO account_transactions
          (id, entity_type, created_at, updated_at, deleted_at, device_id,
           sync_status, store_id, branch_id, version,
           last_modified_by_device_id, sort_index, account_type, account_id,
           account_name, transaction_date, transaction_type, reference_id,
           reference_no, debit, credit, currency, payment_method, note)
        VALUES (?, 'account_transaction', ?, ?, '', ?, 'synced', ?, ?, 1,
           ?, 2, 'supplier', 'm01-w1-aux071-calc-supplier',
           'M01 W1 materialized supplier', ?, 'paymentPaid', ?,
           'M01-W1-LEGACY-PAYMENT', 7.21, 0, 'USD', 'Cash', 'payment')
        ''', variables: <Variable<Object>>[
        const Variable<String>('m01-w1-aux071-calc-payment'),
        Variable<String>(now),
        Variable<String>(now),
        Variable<String>(deviceId),
        Variable<String>(storeId),
        Variable<String>(branchId),
        Variable<String>(deviceId),
        Variable<String>(now),
        const Variable<String>('m01-w1-aux071-calc-payment'),
      ]);
      final locationBefore = await db.customSelect('''
        SELECT current_balance FROM cash_locations
        WHERE id = 'cl_main_drawer'
        ''').getSingle();
      final service = PaymentVoucherService(db);

      await Future.wait<void>(<Future<void>>[
        service.backfillLegacyCashLedger(),
        service.backfillLegacyCashLedger(),
      ]);
      await service.backfillLegacyCashLedger();

      final rows = await db.customSelect('''
        SELECT reference_id, amount, direction, party_type, party_id, currency
        FROM cash_ledger_transactions
        WHERE reference_type = 'legacy_account_transaction'
          AND reference_id IN (?, ?)
        ORDER BY reference_id
        ''', variables: const <Variable<Object>>[
        Variable<String>('m01-w1-aux071-calc-payment'),
        Variable<String>('m01-w1-aux071-calc-receipt'),
      ]).get();
      final locationAfter = await db.customSelect('''
        SELECT current_balance FROM cash_locations
        WHERE id = 'cl_main_drawer'
        ''').getSingle();
      final receipt = rows.singleWhere(
        (row) =>
            row.read<String>('reference_id') == 'm01-w1-aux071-calc-receipt',
      );
      final payment = rows.singleWhere(
        (row) =>
            row.read<String>('reference_id') == 'm01-w1-aux071-calc-payment',
      );

      expect(rows, hasLength(2));
      expect(receipt.read<double>('amount'), 19.37);
      expect(receipt.read<String>('direction'), 'in');
      expect(receipt.read<String>('party_type'), 'customer');
      expect(receipt.read<String>('party_id'), 'm01-w1-aux071-calc-customer');
      expect(receipt.read<String>('currency'), 'USD');
      expect(payment.read<double>('amount'), 7.21);
      expect(payment.read<String>('direction'), 'out');
      expect(payment.read<String>('party_type'), 'supplier');
      expect(payment.read<String>('party_id'), 'm01-w1-aux071-calc-supplier');
      expect(payment.read<String>('currency'), 'USD');
      expect(
        locationAfter.read<double>('current_balance'),
        locationBefore.read<double>('current_balance'),
      );
    },
  );
}
