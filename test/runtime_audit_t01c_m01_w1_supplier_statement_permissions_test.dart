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
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/suppliers/suppliers_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _StatementPrintObserver extends PrintingPlatform {
  bool called = false;
  int calls = 0;
  String? name;
  PdfPageFormat? format;
  final output = Completer<Uint8List>();
  final secondOutput = Completer<Uint8List>();
  final fourthOutput = Completer<Uint8List>();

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
    called = true;
    calls += 1;
    this.name = name;
    this.format = format;
    final bytes = await onLayout(format);
    if (!output.isCompleted) output.complete(bytes);
    if (calls == 2 && !secondOutput.isCompleted) secondOutput.complete(bytes);
    if (calls == 4 && !fourthOutput.isCompleted) fourthOutput.complete(bytes);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only statement print dispatch is observed.');
}

Future<void> _setSupplierStatementActor(AppStore store,
    {required bool canViewLedger}) async {
  final grants = <String>{AppPermission.suppliersView};
  if (canViewLedger) grants.add(AppPermission.suppliersLedgerView);
  final actorId = canViewLedger
      ? 'm01-w1-supplier-statement-viewer'
      : 'm01-w1-supplier-statement-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-supplier-statement-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: actorId,
    permissions: grants,
    rememberLogin: false,
  );
}

Widget _wrapSupplierPage(Widget child) => MaterialApp(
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

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'supplier ledger grant enables statement print and view-only actor cannot use it',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateSupplier(
          const Supplier(
            id: 'm01-w1-statement-supplier',
            name: 'M01 W1 statement supplier',
            phone: '555-0110',
            address: 'Audit address',
            notes: '',
          ),
        );
        await _setSupplierStatementActor(ready, canViewLedger: true);
        return ready;
      }))!;

      await tester.pumpWidget(
        _wrapSupplierPage(SuppliersPage(store: store)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SuppliersPage)));
      final statement = find.byTooltip(tr.text('print_account_statement'));
      expect(statement, findsOneWidget);
      expect(tester.widget<IconButton>(statement).onPressed, isNotNull);

      await tester.runAsync(
          () => _setSupplierStatementActor(store, canViewLedger: false));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final restricted = find.byTooltip(tr.text('print_account_statement'));
      expect(restricted, findsOneWidget);
      expect(tester.widget<IconButton>(restricted).onPressed, isNull);
    },
  );

  testWidgets(
    'cancelling the supplier statement date range produces no print output',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateSupplier(
          const Supplier(
            id: 'm01-w1-statement-cancel-supplier',
            name: 'M01 W1 statement cancel supplier',
            phone: '555-0111',
            address: 'Audit address',
            notes: '',
          ),
        );
        await _setSupplierStatementActor(ready, canViewLedger: true);
        return ready;
      }))!;
      final observer = _StatementPrintObserver();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.pumpWidget(
        _wrapSupplierPage(SuppliersPage(store: store)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SuppliersPage)));
      final statement = find.byTooltip(tr.text('print_account_statement'));
      expect(statement, findsOneWidget);
      await tester.tap(statement);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(DateRangePickerDialog), findsNothing);
      expect(observer.called, isFalse);
    },
  );

  testWidgets(
    'supplier statement action prints the selected supplier ledger as a PDF',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final setup = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.catalog.addOrUpdateProduct(support.phase5Product(
          id: 'm01-w1-statement-product',
          code: 'M01-W1-STATEMENT',
          name: 'M01 W1 statement product',
          stock: 0,
          price: 12,
          cost: 5,
        ));
        const supplierId = 'm01-w1-statement-ledger-supplier';
        await ready.commerce.addOrUpdateSupplier(
          const Supplier(
            id: supplierId,
            name: 'M01 W1 statement ledger supplier',
            phone: '555-0112',
            address: 'Audit address',
            notes: '',
          ),
        );
        final purchase = await ready.commerce.createPurchase(
          supplierId: supplierId,
          supplierName: 'M01 W1 statement ledger supplier',
          receiveNow: true,
          paymentStatus: 'credit',
          paymentMethod: 'Credit',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: 'm01-w1-statement-product',
              productName: 'M01 W1 statement product',
              quantity: 2,
              unitCost: 5,
            ),
          ],
        );
        await ready.accounting.refreshFromSqlite();
        return (store: ready, supplierId: supplierId, purchaseId: purchase.id);
      }))!;
      final ledgerRows = setup.store.accounting.transactionsForAccount(
        'supplier',
        'm01-w1-statement-ledger-supplier',
      );
      expect(ledgerRows, hasLength(1));
      expect(ledgerRows.single.credit, 10);
      expect(ledgerRows.single.referenceId, setup.purchaseId);
      final persistedLedger = await SqliteMigrationManager.database!.customSelect(
        'SELECT account_type, account_id, reference_id, credit '
        'FROM account_transactions WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(ledgerRows.single.id),
        ],
      ).getSingle();
      expect(persistedLedger.read<String>('account_type'), 'supplier');
      expect(persistedLedger.read<String>('account_id'), setup.supplierId);
      expect(persistedLedger.read<String>('reference_id'), setup.purchaseId);
      expect(persistedLedger.read<double>('credit'), 10);

      await _setSupplierStatementActor(setup.store, canViewLedger: true);
      final observer = _StatementPrintObserver();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);
      await tester.pumpWidget(
        _wrapSupplierPage(SuppliersPage(store: setup.store)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr =
          AppLocalizations.of(tester.element(find.byType(SuppliersPage)));
      final statement = find.byTooltip(tr.text('print_account_statement'));
      expect(statement, findsOneWidget);
      await tester.tap(statement);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final bytes = await tester.runAsync(
        () => observer.output.future.timeout(const Duration(seconds: 10)),
      );
      expect(observer.called, isTrue);
      expect(observer.name, 'account-statement-M01 W1 statement ledger supplier');
      expect(observer.format?.width, PdfPageFormat.a4.width);
      expect(observer.format?.height, PdfPageFormat.a4.height);
      expect(String.fromCharCodes(bytes!), startsWith('%PDF-'));

      await tester.tap(statement);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final retriedBytes = await tester.runAsync(
        () => observer.secondOutput.future.timeout(const Duration(seconds: 10)),
      );
      expect(observer.calls, 2);
      expect(observer.name, 'account-statement-M01 W1 statement ledger supplier');
      expect(String.fromCharCodes(retriedBytes!), startsWith('%PDF-'));

      final statementTransactions =
          setup.store.accounting.transactionsForAccount(
        'supplier',
        setup.supplierId,
      );
      final ledgerSnapshotBeforeConcurrentPrint =
          await SqliteMigrationManager.database!.customSelect(
        'SELECT id, reference_id, debit, credit FROM account_transactions '
        "WHERE account_type = 'supplier' AND account_id = ? "
        'ORDER BY rowid',
        variables: <Variable<Object>>[Variable<String>(setup.supplierId)],
      ).get();
      await tester.runAsync(() async {
        await Future.wait(<Future<void>>[
          AccountStatementPdfService.printAccountStatement(
            accountType: 'supplier',
            accountName: 'M01 W1 statement ledger supplier',
            transactions: statementTransactions,
            from: DateTime.utc(2000),
            to: DateTime.utc(2100),
            profile: setup.store.runtime.profile,
          ),
          AccountStatementPdfService.printAccountStatement(
            accountType: 'supplier',
            accountName: 'M01 W1 statement ledger supplier',
            transactions: statementTransactions,
            from: DateTime.utc(2000),
            to: DateTime.utc(2100),
            profile: setup.store.runtime.profile,
          ),
        ]);
        await observer.fourthOutput.future.timeout(const Duration(seconds: 10));
      });
      expect(observer.calls, 4);
      final ledgerSnapshotAfterConcurrentPrint =
          await SqliteMigrationManager.database!.customSelect(
        'SELECT id, reference_id, debit, credit FROM account_transactions '
        "WHERE account_type = 'supplier' AND account_id = ? "
        'ORDER BY rowid',
        variables: <Variable<Object>>[Variable<String>(setup.supplierId)],
      ).get();
      expect(
        ledgerSnapshotAfterConcurrentPrint.map((row) => row.data),
        ledgerSnapshotBeforeConcurrentPrint.map((row) => row.data),
      );
    },
  );
}
