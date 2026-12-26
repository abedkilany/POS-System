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
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/journal_entry.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _AccountingReportPrintObserver extends PrintingPlatform {
  int calls = 0;
  String? name;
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
    this.name = name;
    document = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only accounting report print dispatch is observed.');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'accounting report and journal routes are denied without accounting view permission',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const actorId = 'm01-w2-report-reader-without-accounting-view';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 restricted report reader',
          username: actorId,
          roleId: 'm01-w2-report-reader-without-accounting-view-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 restricted report reader',
        permissions: const <AppPermission>{},
        rememberLogin: false,
      );
      expect(store.security.canViewAccounting, isFalse);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      expect(find.text(tr.text('no_access_accounting_data')), findsOneWidget);
      expect(find.text(tr.text('income_statement')), findsNothing);
      // AUD-T01C-M01-W2-RPT004-PERMISSIONS
      expect(find.text(tr.text('cash_flow_statement')), findsNothing);
      expect(find.text(tr.text('journal_entries')), findsNothing);
      expect(find.text(tr.text('manufacturing_waste')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'accounting report custom date range honors the supported lower boundary',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final observer = _AccountingReportPrintObserver();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );

      await tester.tap(find.text('Financial reports').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final rangeSelector = find.byType(DropdownButton).first;
      await tester.tap(rangeSelector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom range').last);
      await tester.pumpAndSettle();

      final picker = tester.widget<DateRangePickerDialog>(
        find.byType(DateRangePickerDialog),
      );
      expect(picker.firstDate, DateTime(2000));
      expect(picker.lastDate, DateTime(DateTime.now().year + 5, 12, 31));
      final initialRange = picker.initialDateRange;
      expect(initialRange, isNotNull);
      expect(initialRange!.start.isBefore(picker.firstDate), isFalse);
      expect(initialRange.end.isAfter(picker.lastDate), isFalse);
      final lowerBoundary = picker.firstDate;
      Navigator.of(tester.element(find.byType(DateRangePickerDialog))).pop(
        DateTimeRange(start: lowerBoundary, end: lowerBoundary),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.textContaining('2000'), findsWidgets);
      expect(find.text(tr.text('no_journal_entries_found')), findsOneWidget);
      await tester.tap(find.byTooltip(tr.text('print')).last);
      await tester.pumpAndSettle();
      expect(observer.calls, 1);
      expect(observer.document, isNotNull);
      expect(String.fromCharCodes(observer.document!), startsWith('%PDF-'));
      expect(observer.document!.length, greaterThan(1000));
    },
  );

  testWidgets(
    'AUD-T01C-M01-W2-RPT019-CALC accounting report print retains fixture account signs',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final cashAccount = await AccountingService.resolveAccountRole('cash');
      final salesAccount =
          await AccountingService.resolveAccountRole('sales_revenue');
      await AccountingService.createPostedEntry(JournalEntryDraft(
        entryDate: DateTime.now(),
        referenceType: 'm01_w2_rpt019_print_calculation',
        referenceId: 'm01-w2-rpt019-print-calculation',
        referenceNo: 'M01-W2-RPT019-PRINT-CALC',
        description: 'M01 W2 printed trial balance calculation fixture',
        lines: <JournalLineDraft>[
          JournalLineDraft(accountId: cashAccount, debit: 44, credit: 0),
          JournalLineDraft(accountId: salesAccount, debit: 0, credit: 44),
        ],
      ));
      final fixtureAccounts = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, code FROM accounts WHERE id IN (?, ?)',
        variables: <Variable<Object>>[
          Variable<String>(cashAccount),
          Variable<String>(salesAccount),
        ],
      ).get();
      final accountCodes = <String, String>{
        for (final row in fixtureAccounts)
          row.read<String>('id'): row.read<String>('code'),
      };
      const actorId = 'm01-w2-accounting-view-only-print-user';
      const grants = <AppPermission>{AppPermission.accountingView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 accounting view only',
          username: actorId,
          roleId: 'm01-w2-accounting-view-only-print-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 accounting view only',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewAccounting, isTrue);
      expect(store.security.canManageAccounting, isFalse);
      final observer = _AccountingReportPrintObserver();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Financial reports').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      final reportTable = tester.widget<DataTable>(find.byType(DataTable).first);
      DataRow rowFor(String accountId) => reportTable.rows.singleWhere(
            (row) =>
                (row.cells.first.child as Text).data == accountCodes[accountId],
          );
      final cashRow = rowFor(cashAccount);
      final salesRow = rowFor(salesAccount);
      final fortyFour = formatUsdReferenceAmount(44, store.runtime.profile);
      final zero = formatUsdReferenceAmount(0, store.runtime.profile);
      expect((cashRow.cells[3].child as Text).data, fortyFour);
      expect((cashRow.cells[4].child as Text).data, zero);
      expect((salesRow.cells[3].child as Text).data, zero);
      expect((salesRow.cells[4].child as Text).data, fortyFour);
      final totals = reportTable.rows.last;
      expect((totals.cells[3].child as Text).data, fortyFour);
      expect((totals.cells[4].child as Text).data, fortyFour);
      final printButton = find.byTooltip(tr.text('print'));
      expect(printButton, findsOneWidget);
      await tester.tap(printButton);
      await tester.pumpAndSettle();

      expect(observer.calls, 1);
      expect(observer.name, tr.text('trial_balance'));
      expect(String.fromCharCodes(observer.document!), startsWith('%PDF-'));
    },
  );

  test(
    'income statement reversed date range returns no activity',
    () async {
      await support.readyPhase5SqliteStore();
      final from = DateTime.utc(2039, 6, 2);
      final to = DateTime.utc(2039, 6, 1);

      final report = await AccountingService.incomeStatementReport(
        from: from,
        to: to,
      );

      expect(report.grossSales, 0);
      expect(report.salesReturns, 0);
      expect(report.salesDiscounts, 0);
      expect(report.netSales, 0);
      expect(report.costOfGoodsSold, 0);
      expect(report.grossProfit, 0);
      expect(report.expenses, 0);
      expect(report.otherRevenue, 0);
      expect(report.netProfit, 0);
      expect(report.costOfSalesLines, isEmpty);
      expect(report.expenseLines, isEmpty);
      expect(report.otherRevenueLines, isEmpty);
    },
  );

  test(
    'income statement reflects posted SQLite revenue visible through independent query',
    () async {
      await support.readyPhase5SqliteStore();
      final cashAccount = await AccountingService.resolveAccountRole('cash');
      final salesAccount =
          await AccountingService.resolveAccountRole('sales_revenue');
      final date = DateTime.utc(2041, 3, 14, 10);
      await AccountingService.createPostedEntry(JournalEntryDraft(
        entryDate: date,
        referenceType: 'm01_w2_income_statement_physical',
        referenceId: 'm01-w2-income-statement-physical-row',
        referenceNo: 'M01-W2-INCOME-PHYSICAL-ROW',
        description: 'M01 W2 persisted income statement fixture',
        lines: <JournalLineDraft>[
          JournalLineDraft(accountId: cashAccount, debit: 44, credit: 0),
          JournalLineDraft(accountId: salesAccount, debit: 0, credit: 44),
        ],
      ));

      final persistedRows = await SqliteMigrationManager.database!
          .customSelect(
            "SELECT COUNT(*) AS count FROM journal_entries "
            "WHERE reference_id = ? AND status = 'posted' AND deleted_at = ''",
            variables: const <Variable<Object>>[
              Variable<String>('m01-w2-income-statement-physical-row'),
            ],
          )
          .getSingle();
      final report = await AccountingService.incomeStatementReport(
        from: DateTime.utc(2041, 3, 14),
        to: DateTime.utc(2041, 3, 14, 23, 59, 59, 999),
      );

      expect(persistedRows.read<int>('count'), 1);
      expect(report.grossSales, 44);
      expect(report.netSales, 44);
      expect(report.grossProfit, 44);
      expect(report.netProfit, 44);
    },
  );

  test(
    'balance sheet includes persisted cash and reconciles its linked revenue',
    () async {
      await support.readyPhase5SqliteStore();
      final cashAccount = await AccountingService.resolveAccountRole('cash');
      final salesAccount =
          await AccountingService.resolveAccountRole('sales_revenue');
      final date = DateTime.utc(2042, 9, 8, 11);
      await AccountingService.createPostedEntry(JournalEntryDraft(
        entryDate: date,
        referenceType: 'm01_w2_balance_sheet_cross_module',
        referenceId: 'm01-w2-balance-sheet-revenue-row',
        referenceNo: 'M01-W2-BALANCE-REVENUE-ROW',
        description: 'M01 W2 balance sheet and revenue fixture',
        lines: <JournalLineDraft>[
          JournalLineDraft(accountId: cashAccount, debit: 31, credit: 0),
          JournalLineDraft(accountId: salesAccount, debit: 0, credit: 31),
        ],
      ));

      final persistedLines = await SqliteMigrationManager.database!
          .customSelect(
            'SELECT account_id AS accountId, debit, credit '
            'FROM journal_lines WHERE entry_id IN '
            '(SELECT id FROM journal_entries WHERE reference_id = ?)',
            variables: const <Variable<Object>>[
              Variable<String>('m01-w2-balance-sheet-revenue-row'),
            ],
          )
          .get();
      final report = await AccountingService.balanceSheetReport(
        asOf: DateTime.utc(2042, 9, 8, 23, 59, 59, 999),
      );

      expect(persistedLines, hasLength(2));
      expect(report.assets, 31);
      expect(report.liabilities, 0);
      expect(report.retainedEarnings, 31);
      expect(report.liabilitiesAndEquity, 31);
      expect(report.difference, 0);
    },
  );

  test(
    'manufacturing waste report reads the completed order waste record',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm01-w2-waste-report-raw',
        code: 'M01-W2-WASTE-RAW',
        name: 'M01 W2 waste report raw',
        stock: 0,
        cost: 2,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm01-w2-waste-report-finished',
        code: 'M01-W2-WASTE-FINISHED',
        name: 'M01 W2 waste report finished',
        stock: 0,
        cost: 0,
      ));
      final rawWarehouse = await store.inventory.createWarehouse(
        name: 'M01 W2 waste raw warehouse',
        code: 'M01-W2-WASTE-RAW',
      );
      final finishedWarehouse = await store.inventory.createWarehouse(
        name: 'M01 W2 waste finished warehouse',
        code: 'M01-W2-WASTE-FIN',
      );
      await store.inventory.adjustStock(
        productId: 'm01-w2-waste-report-raw',
        warehouseId: rawWarehouse.id,
        quantityDelta: 5,
        reason: 'M01 W2 waste report fixture stock',
      );
      final bom = await store.inventory.createBillOfMaterials(
        name: 'M01 W2 waste report BOM',
        outputProductId: 'm01-w2-waste-report-finished',
        outputQuantity: 1,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'm01-w2-waste-report-raw',
            productName: 'M01 W2 waste report raw',
            quantity: 4,
            unitCost: 2,
          ),
        ],
      );
      final started = await store.inventory.startManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
        rawMaterialsWarehouseId: rawWarehouse.id,
        finishedGoodsWarehouseId: finishedWarehouse.id,
      );
      final completed = await store.inventory.finishManufacturingOrder(
        orderId: started.id,
        actualQuantity: 1,
        actualConsumedQuantities: const <String, double>{
          'm01-w2-waste-report-raw': 4,
        },
        wasteQuantities: const <String, double>{
          'm01-w2-waste-report-raw': 1,
        },
        wasteReasons: const <String, String>{
          'm01-w2-waste-report-raw': 'M01 W2 trim loss',
        },
      );

      final persistedOrder = await SqliteMigrationManager.database!
          .customSelect(
            'SELECT id, total_waste_cost FROM manufacturing_orders WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(completed.id)],
          )
          .getSingle();
      final report = await AccountingService.manufacturingWasteReport();
      final row = report.singleWhere((item) => item.orderId == completed.id);

      expect(persistedOrder.read<String>('id'), completed.id);
      expect((persistedOrder.read<num>('total_waste_cost')).toDouble(), 2);
      expect(row.productId, 'm01-w2-waste-report-raw');
      expect(row.quantity, 1);
      expect(row.unitCost, 2);
      expect(row.value, 2);
      expect(row.reason, 'M01 W2 trim loss');
    },
  );
}
