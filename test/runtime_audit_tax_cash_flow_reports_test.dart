import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/models/accounting_account.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';

import 'support/test_business_session_context.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

Future<VentioDriftDatabase> _openReportDatabase() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  await AccountingService.updateDefaultVatRatePercent(
    0,
    authorization: TestBusinessSessionContext(),
  );
  return db;
}

Future<void> _postReportEntry({
  required DateTime date,
  required String referenceType,
  required String referenceId,
  required List<JournalLineDraft> lines,
}) async {
  await AccountingService.createPostedEntry(
    JournalEntryDraft(
      entryDate: date,
      referenceType: referenceType,
      referenceId: referenceId,
      referenceNo: referenceId,
      description: 'Independent report fixture',
      lines: lines,
    ),
  );
}

JournalLineDraft _debit(String accountId, double amount) =>
    JournalLineDraft(accountId: accountId, debit: amount, credit: 0);

JournalLineDraft _credit(String accountId, double amount) =>
    JournalLineDraft(accountId: accountId, debit: 0, credit: amount);

Future<AccountingAccount> _createReportAccount({
  required String code,
  required String name,
  required String type,
  required String normalBalance,
  String subtype = '',
}) {
  return AccountingService.createAccount(
    code: code,
    name: name,
    type: type,
    normalBalance: normalBalance,
    subtype: subtype,
  );
}

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test('R13 RPT-004 and RPT-017 reject reversed report dates', () async {
    final db = await _openReportDatabase();
    addTearDown(db.close);
    final start = DateTime.utc(2036, 2, 17);
    final end = DateTime.utc(2036, 2, 18);
    final before = await db.customSelect('SELECT COUNT(*) AS n FROM journal_entries').getSingle();
    await expectLater(AccountingService.cashFlowStatementReport(from: end, to: start),
        throwsArgumentError);
    await expectLater(AccountingService.generalLedgerReport(from: end, to: start),
        throwsArgumentError);
    await AccountingService.cashFlowStatementReport(from: start, to: end);
    await AccountingService.generalLedgerReport(from: start, to: end);
    final after = await db.customSelect('SELECT COUNT(*) AS n FROM journal_entries').getSingle();
    expect(after.read<int>('n'), before.read<int>('n'));
  });

  test(
    'trial balance columns and financial statements match independent period fixtures',
    () async {
      final db = await _openReportDatabase();
      addTearDown(db.close);

      final cash = await AccountingService.resolveAccountRole('cash');
      final sales = await AccountingService.resolveAccountRole('sales_revenue');
      final returns =
          await AccountingService.resolveAccountRole('sales_returns');
      final discounts =
          await AccountingService.resolveAccountRole('sales_discounts');
      final cogs = await AccountingService.resolveAccountRole('cogs');
      final inventory =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      final rent = await AccountingService.resolveAccountRole('rent_expense');
      final other =
          await AccountingService.resolveAccountRole('other_revenue');
      final from = DateTime.utc(2036, 2, 17);
      final to = DateTime.utc(2036, 2, 18, 23, 59);

      await _postReportEntry(
        date: from.subtract(const Duration(days: 1)),
        referenceType: 'audit_report',
        referenceId: 'opening',
        lines: [_debit(cash, 50), _credit(other, 50)],
      );
      await _postReportEntry(
        date: from.add(const Duration(hours: 1)),
        referenceType: 'audit_report',
        referenceId: 'sale',
        lines: [
          _debit(cash, 80),
          _debit(returns, 10),
          _debit(discounts, 10),
          _credit(sales, 100),
        ],
      );
      await _postReportEntry(
        date: from.add(const Duration(hours: 2)),
        referenceType: 'audit_report',
        referenceId: 'cost',
        lines: [_debit(cogs, 30), _credit(inventory, 30)],
      );
      await _postReportEntry(
        date: from.add(const Duration(hours: 3)),
        referenceType: 'audit_report',
        referenceId: 'rent',
        lines: [_debit(rent, 12), _credit(cash, 12)],
      );
      await _postReportEntry(
        date: to.add(const Duration(seconds: 1)),
        referenceType: 'audit_report',
        referenceId: 'future',
        lines: [_debit(cash, 900), _credit(other, 900)],
      );

      final trial = await AccountingService.trialBalanceReport(
        from: from,
        to: to,
      );
      final cashRow = trial.singleWhere((row) => row.accountId == cash);
      final salesRow = trial.singleWhere((row) => row.accountId == sales);
      final returnRow = trial.singleWhere((row) => row.accountId == returns);
      final discountRow =
          trial.singleWhere((row) => row.accountId == discounts);
      final inventoryRow =
          trial.singleWhere((row) => row.accountId == inventory);
      final otherRow = trial.singleWhere((row) => row.accountId == other);

      expect(cashRow.debit, 80);
      expect(cashRow.credit, 12);
      expect(cashRow.debitBalance, 118);
      expect(cashRow.creditBalance, 0);
      expect(salesRow.debitBalance, 0);
      expect(salesRow.creditBalance, 100);
      expect(returnRow.debitBalance, 10);
      expect(discountRow.debitBalance, 10);
      expect(inventoryRow.creditBalance, 30);
      expect(otherRow.creditBalance, 50);

      double total(double Function(TrialBalanceRowReport row) value) =>
          trial.fold<double>(0, (sum, row) => sum + value(row));
      expect(total((row) => row.debit), 142);
      expect(total((row) => row.credit), 142);
      expect(total((row) => row.debitBalance), 180);
      expect(total((row) => row.creditBalance), 180);

      final income = await AccountingService.incomeStatementReport(
        from: from,
        to: to,
      );
      expect(income.grossSales, 100);
      expect(income.salesReturns, 10);
      expect(income.salesDiscounts, 10);
      expect(income.netSales, 80);
      expect(income.costOfGoodsSold, 30);
      expect(income.grossProfit, 50);
      expect(income.expenses, 12);
      expect(income.otherRevenue, 0);
      expect(income.netProfit, 38);
      expect(
        income.expenseLines
            .where((line) => line.accountId == rent)
            .fold<double>(0, (sum, line) => sum + line.amount),
        12,
      );

      final cashLedger = await AccountingService.generalLedgerReport(
        accountId: cash,
        from: from,
        to: to,
      );
      expect(cashLedger, hasLength(1));
      expect(cashLedger.single.openingBalance, 50);
      expect(cashLedger.single.totalDebit, 80);
      expect(cashLedger.single.totalCredit, 12);
      expect(cashLedger.single.closingBalance, 118);

      final balance = await AccountingService.balanceSheetReport(asOf: to);
      expect(balance.assets, 88);
      expect(balance.currentAssets, 88);
      expect(balance.retainedEarnings, 88);
      expect(balance.liabilitiesAndEquity, 88);
      expect(balance.difference, closeTo(0, 0.0001));
    },
  );

  test(
    'cash flow report classifies journal movements and reconciles opening to closing cash',
    () async {
      final db = await _openReportDatabase();
      addTearDown(db.close);

      final cash = await AccountingService.resolveAccountRole('cash');
      final sales = await AccountingService.resolveAccountRole('sales_revenue');
      final rent = await AccountingService.resolveAccountRole('rent_expense');
      final fixedAsset = await _createReportAccount(
        code: '9971',
        name: 'Cash flow fixed asset fixture',
        type: 'asset',
        normalBalance: 'debit',
        subtype: 'fixed_assets',
      );
      final loan = await _createReportAccount(
        code: '9972',
        name: 'Cash flow loan fixture',
        type: 'liability',
        normalBalance: 'credit',
        subtype: 'long_term_loans',
      );
      final from = DateTime.utc(2036, 4, 10);
      final to = DateTime.utc(2036, 4, 10, 23, 59);
      final investmentDate = from.add(const Duration(hours: 3));

      await _postReportEntry(
        date: from.subtract(const Duration(days: 1)),
        referenceType: 'audit_cash_flow',
        referenceId: 'prior-cash',
        lines: [_debit(cash, 40), _credit(sales, 40)],
      );
      await _postReportEntry(
        date: from.add(const Duration(hours: 1)),
        referenceType: 'audit_cash_flow',
        referenceId: 'operating-in',
        lines: [_debit(cash, 100), _credit(sales, 100)],
      );
      await _postReportEntry(
        date: from.add(const Duration(hours: 2)),
        referenceType: 'audit_cash_flow',
        referenceId: 'operating-out',
        lines: [_debit(rent, 30), _credit(cash, 30)],
      );
      await _postReportEntry(
        date: investmentDate,
        referenceType: 'fixed_asset_purchase',
        referenceId: 'investment-out',
        lines: [_debit(fixedAsset.id, 20), _credit(cash, 20)],
      );
      await _postReportEntry(
        date: from.add(const Duration(hours: 4)),
        referenceType: 'loan_receipt',
        referenceId: 'financing-in',
        lines: [_debit(cash, 50), _credit(loan.id, 50)],
      );
      await _postReportEntry(
        date: to.add(const Duration(seconds: 1)),
        referenceType: 'audit_cash_flow',
        referenceId: 'future-cash',
        lines: [_debit(cash, 500), _credit(sales, 500)],
      );

      final report = await AccountingService.cashFlowStatementReport(
        from: from,
        to: to,
      );
      expect(report.openingCash, 40);
      expect(report.operatingInflows, 100);
      expect(report.operatingOutflows, 30);
      expect(report.operatingNet, 70);
      expect(report.investingInflows, 0);
      expect(report.investingOutflows, 20);
      expect(report.investingNet, -20);
      expect(report.financingInflows, 50);
      expect(report.financingOutflows, 0);
      expect(report.financingNet, 50);
      expect(report.netChangeInCash, 100);
      expect(report.closingCash, 140);
      expect(report.lines, hasLength(4));

      final investmentLine = report.lines.singleWhere(
        (line) => line.referenceNo == 'investment-out',
      );
      expect(investmentLine.entryDate, investmentDate);
      expect(investmentLine.referenceType, 'fixed_asset_purchase');
      expect(investmentLine.description, 'Independent report fixture');
      expect(investmentLine.category.name, 'investing');
      expect(investmentLine.inflow, 0);
      expect(investmentLine.outflow, 20);
      expect(investmentLine.netCashFlow, -20);
    },
  );

  test(
    'tax report reads mapped tax accounts and excludes entries outside the selected period',
    () async {
      final db = await _openReportDatabase();
      addTearDown(db.close);

      final cash = await AccountingService.resolveAccountRole('cash');
      final salesTax = await _createReportAccount(
        code: '9973',
        name: 'Sales tax report fixture',
        type: 'liability',
        normalBalance: 'credit',
      );
      final purchaseTax = await _createReportAccount(
        code: '9974',
        name: 'Purchase tax report fixture',
        type: 'asset',
        normalBalance: 'debit',
      );
      final taxPayable = await _createReportAccount(
        code: '9975',
        name: 'Tax payable report fixture',
        type: 'liability',
        normalBalance: 'credit',
      );
      await AccountingService.updateDefaultAccount(
        key: 'default_sales_tax_account_id',
        accountId: salesTax.id,
      );
      await AccountingService.updateDefaultAccount(
        key: 'default_purchase_tax_account_id',
        accountId: purchaseTax.id,
      );
      await AccountingService.updateDefaultAccount(
        key: 'default_tax_payable_account_id',
        accountId: taxPayable.id,
      );

      final from = DateTime.utc(2036, 5, 12);
      final to = DateTime.utc(2036, 5, 12, 23, 59);
      await _postReportEntry(
        date: from.subtract(const Duration(days: 1)),
        referenceType: 'audit_tax',
        referenceId: 'prior-output-tax',
        lines: [_debit(cash, 2), _credit(salesTax.id, 2)],
      );
      await _postReportEntry(
        date: from.add(const Duration(hours: 1)),
        referenceType: 'audit_tax',
        referenceId: 'current-output-tax',
        lines: [_debit(cash, 15), _credit(salesTax.id, 15)],
      );
      await _postReportEntry(
        date: from.add(const Duration(hours: 2)),
        referenceType: 'audit_tax',
        referenceId: 'current-input-tax',
        lines: [_debit(purchaseTax.id, 5), _credit(cash, 5)],
      );
      await _postReportEntry(
        date: from.add(const Duration(hours: 3)),
        referenceType: 'audit_tax',
        referenceId: 'current-payable-movement',
        lines: [_debit(cash, 10), _credit(taxPayable.id, 10)],
      );
      await _postReportEntry(
        date: to.add(const Duration(seconds: 1)),
        referenceType: 'audit_tax',
        referenceId: 'future-output-tax',
        lines: [_debit(cash, 100), _credit(salesTax.id, 100)],
      );

      final report = await AccountingService.taxReport(from: from, to: to);
      expect(report.outputTax, 15);
      expect(report.inputTax, 5);
      expect(report.netTaxPayable, 10);
      expect(report.payableAccountMovement, 10);
      expect(report.from, from);
      expect(report.to, to);
    },
  );

  test(
    'journal entry summary and detail amounts match persisted posting lines',
    () async {
      final db = await _openReportDatabase();
      addTearDown(db.close);

      final cash = await AccountingService.resolveAccountRole('cash');
      final sales = await AccountingService.resolveAccountRole('sales_revenue');
      final date = DateTime.utc(2036, 6, 3, 10);
      await _postReportEntry(
        date: date,
        referenceType: 'audit_journal_report',
        referenceId: 'journal-report-25',
        lines: [_debit(cash, 25), _credit(sales, 25)],
      );

      final summaries = await AccountingService.listJournalEntrySummaries(
        from: date,
        to: date.add(const Duration(hours: 1)),
        status: 'posted',
        search: 'journal-report-25',
      );
      expect(summaries, hasLength(1));
      final summary = summaries.single;
      expect(summary.referenceId, 'journal-report-25');
      expect(summary.totalDebit, 25);
      expect(summary.totalCredit, 25);
      expect(summary.lineCount, 2);

      final details =
          await AccountingService.journalEntryDetails(entryId: summary.id);
      expect(details, hasLength(1));
      final detail = details.single;
      expect(detail.referenceId, 'journal-report-25');
      expect(detail.totalDebit, 25);
      expect(detail.totalCredit, 25);
      expect(detail.lines, hasLength(2));

      final cashLine =
          detail.lines.singleWhere((line) => line.accountId == cash);
      final salesLine =
          detail.lines.singleWhere((line) => line.accountId == sales);
      expect(cashLine.debit, 25);
      expect(cashLine.credit, 0);
      expect(salesLine.debit, 0);
      expect(salesLine.credit, 25);
    },
  );

  test(
    'inventory valuation report maps BOM class rows to semantic account roles',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-valuation-raw',
        code: 'AV-RAW',
        name: 'Audit valuation raw material',
        stock: 0,
        cost: 3,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-valuation-finished',
        code: 'AV-FG',
        name: 'Audit valuation finished goods',
        stock: 0,
        cost: 0,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-valuation-merchandise',
        code: 'AV-MERCH',
        name: 'Audit valuation merchandise',
        stock: 0,
        cost: 5,
      ));
      final warehouse = await store.inventory.createWarehouse(
        name: 'Audit valuation warehouse',
        code: 'AVW',
      );
      for (final seed in const <({String productId, double quantity})>[
        (productId: 'audit-valuation-raw', quantity: 3),
        (productId: 'audit-valuation-finished', quantity: 2),
        (productId: 'audit-valuation-merchandise', quantity: 4),
      ]) {
        await store.inventory.adjustStock(
          productId: seed.productId,
          warehouseId: warehouse.id,
          quantityDelta: seed.quantity,
          reason: 'Independent valuation category fixture',
        );
      }
      await store.inventory.createBillOfMaterials(
        name: 'Audit valuation classification BOM',
        outputProductId: 'audit-valuation-finished',
        outputQuantity: 1,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'audit-valuation-raw',
            productName: 'Audit valuation raw material',
            quantity: 2,
            unitCost: 3,
          ),
        ],
      );

      final rawAccount =
          await AccountingService.resolveAccountRole('inventory_raw');
      final finishedAccount =
          await AccountingService.resolveAccountRole('inventory_finished');
      final merchandiseAccount =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      final rows = await AccountingService.inventoryValuationReport();
      final raw = rows.singleWhere(
        (row) => row.productId == 'audit-valuation-raw',
      );
      final finished = rows.singleWhere(
        (row) => row.productId == 'audit-valuation-finished',
      );
      final merchandise = rows.singleWhere(
        (row) => row.productId == 'audit-valuation-merchandise',
      );

      expect(raw.warehouseId, warehouse.id);
      expect(raw.quantity, 3);
      expect(raw.inventoryCategory, 'raw_materials');
      expect(raw.inventoryAccountId, rawAccount);
      expect(raw.fallbackInventoryAccountId, merchandiseAccount);

      expect(finished.warehouseId, warehouse.id);
      expect(finished.quantity, 2);
      expect(finished.inventoryCategory, 'finished_goods');
      expect(finished.inventoryAccountId, finishedAccount);
      expect(finished.fallbackInventoryAccountId, merchandiseAccount);

      expect(merchandise.warehouseId, warehouse.id);
      expect(merchandise.quantity, 4);
      expect(merchandise.inventoryCategory, 'merchandise');
      expect(merchandise.inventoryAccountId, merchandiseAccount);
      expect(merchandise.fallbackInventoryAccountId, merchandiseAccount);
    },
  );

  test(
    'inventory count variance report matches approved signed quantities and carrying values',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      for (final seed in const <({
        String id,
        String code,
        String name,
        double cost,
        double quantity,
      })>[
        (
          id: 'audit-count-loss',
          code: 'AC-LOSS',
          name: 'Audit count shortage',
          cost: 10,
          quantity: 10,
        ),
        (
          id: 'audit-count-gain',
          code: 'AC-GAIN',
          name: 'Audit count surplus',
          cost: 4,
          quantity: 5,
        ),
        (
          id: 'audit-count-same',
          code: 'AC-SAME',
          name: 'Audit count unchanged',
          cost: 7,
          quantity: 5,
        ),
      ]) {
        await store.catalog.addOrUpdateProduct(support.phase5Product(
          id: seed.id,
          code: seed.code,
          name: seed.name,
          stock: 0,
          cost: seed.cost,
        ));
      }
      final warehouse = await store.inventory.createWarehouse(
        name: 'Audit count warehouse',
        code: 'ACW',
      );
      for (final seed in const <({String productId, double quantity})>[
        (productId: 'audit-count-loss', quantity: 10),
        (productId: 'audit-count-gain', quantity: 5),
        (productId: 'audit-count-same', quantity: 5),
      ]) {
        await store.inventory.adjustStock(
          productId: seed.productId,
          warehouseId: warehouse.id,
          quantityDelta: seed.quantity,
          reason: 'Independent count variance fixture',
        );
      }

      final session = await store.inventory.createInventoryCountSession(
        notes: 'Independent inventory count oracle',
        warehouseId: warehouse.id,
        warehouseName: warehouse.name,
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: 'audit-count-loss',
        countedQty: 8,
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: 'audit-count-gain',
        countedQty: 6,
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: 'audit-count-same',
        countedQty: 5,
      );
      await store.inventory.approveInventoryCount(session.id);

      final approved = store.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id);
      expect(approved.isApproved, isTrue);
      expect(approved.journalEntryId, isNotEmpty);

      final report = await AccountingService.inventoryCountVarianceReport();
      expect(report, hasLength(2));
      final loss = report.singleWhere(
        (row) => row.productId == 'audit-count-loss',
      );
      final gain = report.singleWhere(
        (row) => row.productId == 'audit-count-gain',
      );

      expect(loss.sessionId, session.id);
      expect(loss.countNo, session.countNo);
      expect(loss.status, 'approved');
      expect(loss.journalEntryId, approved.journalEntryId);
      expect(loss.reversalJournalEntryId, isEmpty);
      expect(loss.productName, 'Audit count shortage');
      expect(loss.systemQuantity, 10);
      expect(loss.countedQuantity, 8);
      expect(loss.differenceQuantity, -2);
      expect(loss.unitCost, 10);
      expect(loss.differenceValue, 20);
      expect(loss.stockMovementId, isNotEmpty);

      expect(gain.sessionId, session.id);
      expect(gain.countNo, session.countNo);
      expect(gain.status, 'approved');
      expect(gain.journalEntryId, approved.journalEntryId);
      expect(gain.reversalJournalEntryId, isEmpty);
      expect(gain.productName, 'Audit count surplus');
      expect(gain.systemQuantity, 5);
      expect(gain.countedQuantity, 6);
      expect(gain.differenceQuantity, 1);
      expect(gain.unitCost, 4);
      expect(gain.differenceValue, 4);
      expect(gain.stockMovementId, isNotEmpty);

      // Approval applies the signed count differences to physical inventory:
      // 10 - 2 for shortage, 5 + 1 for surplus, and no movement for equality.
      expect(
        await store.inventory.totalStockFromSqlite('audit-count-loss'),
        8,
      );
      expect(
        await store.inventory.totalStockFromSqlite('audit-count-gain'),
        6,
      );
      expect(
        await store.inventory.totalStockFromSqlite('audit-count-same'),
        5,
      );
    },
  );


  test(
    'manufacturing reports preserve output, status, journal and waste detail fields',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-report-manufacturing-raw',
        code: 'ARM-RAW',
        name: 'Audit manufacturing material',
        stock: 0,
        cost: 2,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-report-manufacturing-output',
        code: 'ARM-FG',
        name: 'Audit manufactured item',
        stock: 0,
        cost: 0,
      ));
      final rawWarehouse = await store.inventory.createWarehouse(
        name: 'Audit manufacturing raw warehouse',
        code: 'AMR',
      );
      final finishedWarehouse = await store.inventory.createWarehouse(
        name: 'Audit manufacturing finished warehouse',
        code: 'AMF',
      );
      await store.inventory.adjustStock(
        productId: 'audit-report-manufacturing-raw',
        warehouseId: rawWarehouse.id,
        quantityDelta: 10,
        reason: 'Independent manufacturing report fixture',
      );
      final bom = await store.inventory.createBillOfMaterials(
        name: 'Audit manufacturing report BOM',
        outputProductId: 'audit-report-manufacturing-output',
        outputQuantity: 1,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'audit-report-manufacturing-raw',
            productName: 'Audit manufacturing material',
            quantity: 4,
            unitCost: 999,
          ),
        ],
      );
      final started = await store.inventory.startManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
        rawMaterialsWarehouseId: rawWarehouse.id,
        finishedGoodsWarehouseId: finishedWarehouse.id,
      );
      await store.inventory.finishManufacturingOrder(
        orderId: started.id,
        actualQuantity: 1,
        actualConsumedQuantities: const <String, double>{
          'audit-report-manufacturing-raw': 4,
        },
        wasteQuantities: const <String, double>{
          'audit-report-manufacturing-raw': 1,
        },
        wasteReasons: const <String, String>{
          'audit-report-manufacturing-raw': 'Independent trim loss',
        },
      );

      final costRows = await AccountingService.manufacturingOrderCostReport();
      final cost = costRows.singleWhere((row) => row.orderId == started.id);
      expect(cost.orderNo, isNotEmpty);
      expect(cost.outputProductName, 'Audit manufactured item');
      expect(cost.outputQuantity, 1);
      expect(cost.totalMaterialCost, closeTo(8, 0.0001));
      expect(cost.wasteValue, closeTo(2, 0.0001));
      expect(cost.eligibleCost, closeTo(6, 0.0001));
      expect(cost.actualUnitCost, closeTo(6, 0.0001));
      expect(cost.status, 'completed');
      expect(cost.journalEntryId, isNotEmpty);

      final wasteRows = await AccountingService.manufacturingWasteReport();
      final waste = wasteRows.singleWhere((row) => row.orderId == started.id);
      expect(waste.orderNo, cost.orderNo);
      expect(waste.productId, 'audit-report-manufacturing-raw');
      expect(waste.productName, 'Audit manufacturing material');
      expect(waste.quantity, 1);
      expect(waste.unitCost, closeTo(2, 0.0001));
      expect(waste.value, closeTo(2, 0.0001));
      expect(waste.reason, 'Independent trim loss');
      expect(waste.status, 'completed');
    },
  );
}
