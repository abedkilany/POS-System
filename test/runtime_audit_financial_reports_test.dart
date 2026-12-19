import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';
import 'package:drift/native.dart';

import 'support/test_business_session_context.dart';

Future<VentioDriftDatabase> _open() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  await AccountingService.updateDefaultVatRatePercent(0,
      authorization: TestBusinessSessionContext());
  return db;
}

Future<void> _entry(DateTime date, String id, List<JournalLineDraft> lines) async {
  await AccountingService.createPostedEntry(JournalEntryDraft(
    entryDate: date, referenceType: 'audit_report', referenceId: id,
    referenceNo: id, description: 'Audit report fixture', lines: lines));
}

JournalLineDraft _debit(String account, double amount) =>
  JournalLineDraft(accountId: account, debit: amount, credit: 0);
JournalLineDraft _credit(String account, double amount) =>
  JournalLineDraft(accountId: account, debit: 0, credit: amount);

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test('financial statements reconcile by account and period', () async {
    final db = await _open();
    addTearDown(db.close);
    final cash = await AccountingService.resolveAccountRole('cash');
    final sales = await AccountingService.resolveAccountRole('sales_revenue');
    final returns = await AccountingService.resolveAccountRole('sales_returns');
    final discounts = await AccountingService.resolveAccountRole('sales_discounts');
    final cogs = await AccountingService.resolveAccountRole('cogs');
    final inventory = await AccountingService.resolveAccountRole('inventory_merchandise');
    final rent = await AccountingService.resolveAccountRole('rent_expense');
    final other = await AccountingService.resolveAccountRole('other_revenue');
    final start = DateTime.utc(2036, 2, 17);
    final end = DateTime.utc(2036, 2, 18);
    await _entry(start.subtract(const Duration(days: 1)), 'prior',
      [_debit(cash, 50), _credit(other, 50)]);
    await _entry(start.add(const Duration(hours: 1)), 'sale',
      [_debit(cash, 80), _debit(returns, 10), _debit(discounts, 10), _credit(sales, 100)]);
    await _entry(start.add(const Duration(hours: 2)), 'cost',
      [_debit(cogs, 30), _credit(inventory, 30)]);
    await _entry(start.add(const Duration(hours: 3)), 'rent',
      [_debit(rent, 12), _credit(cash, 12)]);
    await _entry(end.add(const Duration(days: 1)), 'future',
      [_debit(cash, 900), _credit(other, 900)]);

    final income = await AccountingService.incomeStatementReport(from: start, to: end);
    expect(income.grossSales, 100);
    expect(income.salesReturns, 10);
    expect(income.salesDiscounts, 10);
    expect(income.netSales, 80);
    expect(income.costOfGoodsSold, 30);
    expect(income.grossProfit, 50);
    expect(income.expenses, 12);
    expect(income.otherRevenue, 0);
    expect(income.netProfit, 38);
    expect(income.expenseLines.where((r) => r.accountId == rent)
        .fold<double>(0, (n, r) => n + r.amount), 12);

    final cashLedger = await AccountingService.generalLedgerReport(
      accountId: cash, from: start, to: end);
    expect(cashLedger, hasLength(1));
    expect(cashLedger.single.openingBalance, 50);
    expect(cashLedger.single.closingBalance, 118);
    expect(cashLedger.single.lines.map((r) => r.referenceId).toSet(), {'sale', 'rent'});

    final trial = await AccountingService.trialBalanceReport(from: start, to: end);
    double debit(String id) => trial.where((r) => r.accountId == id)
      .fold<double>(0, (n, r) => n + r.debit);
    double credit(String id) => trial.where((r) => r.accountId == id)
      .fold<double>(0, (n, r) => n + r.credit);
    expect(debit(cash), 80);
    expect(credit(cash), 12);
    expect(debit(returns), 10);
    expect(debit(discounts), 10);
    expect(credit(sales), 100);
    expect(debit(cogs), 30);
    expect(credit(inventory), 30);
    expect(debit(rent), 12);
    expect(trial.fold<double>(0, (n, r) => n + r.debit), 142);
    expect(trial.fold<double>(0, (n, r) => n + r.credit), 142);

    final balance = await AccountingService.balanceSheetReport(asOf: end);
    expect(balance.difference, closeTo(0, 0.0001));
    expect(balance.retainedEarnings, 88);
  });

  test('reversal preserves source and offsets the original account amounts', () async {
    final db = await _open();
    addTearDown(db.close);
    final cash = await AccountingService.resolveAccountRole('cash');
    final sales = await AccountingService.resolveAccountRole('sales_revenue');
    final date = DateTime.utc(2036, 2, 17, 12);
    await _entry(date, 'reversible', [_debit(cash, 25), _credit(sales, 25)]);
    await AccountingService.reverseEntryForReference(referenceType: 'audit_report',
      referenceId: 'reversible', reason: 'audit reversal', createdBy: 'tester',
      adjustCashLocationBalance: false);
    await AccountingService.reverseEntryForReference(referenceType: 'audit_report',
      referenceId: 'reversible', reason: 'retry', createdBy: 'tester',
      adjustCashLocationBalance: false);
    final rows = await db.customSelect("""
      SELECT je.id, je.reversed_entry_id, jl.account_id, jl.debit, jl.credit
      FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.deleted_at = '' AND je.status IN ('posted', 'reversed')
        AND (je.reference_id = 'reversible' OR je.reversed_entry_id IN (
          SELECT id FROM journal_entries WHERE reference_id = 'reversible'))
    """).get();
    expect(rows, hasLength(4));
    expect(rows.where((r) => (r.data['reversed_entry_id'] ?? '').toString().isNotEmpty),
      hasLength(2));
    for (final account in [cash, sales]) {
      final net = rows.where((r) => r.data['account_id'] == account)
        .fold<double>(0, (n, r) => n + (r.data['debit'] as num).toDouble()
          - (r.data['credit'] as num).toDouble());
      expect(net, closeTo(0, 0.0001));
    }
  });
}
