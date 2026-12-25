import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/expense.dart';

import 'support/test_business_session_context.dart';

// Expected role and account IDs are independent literals from the accounting
// role specification. Do not derive them from the posting implementation.
const _aliasesByRole = <String, List<String>>{
  "rent_expense": <String>["rent", "إيجار", "ايجار"],
  "electricity_expense": <String>["electricity", "كهرباء"],
  "water_expense": <String>["water", "مياه"],
  "telecom_expense": <String>["internet", "phone", "telephone", "telecom", "إنترنت", "انترنت", "هاتف"],
  "payroll_expense": <String>["salaries", "salary", "wages", "bonuses", "bonus", "رواتب", "أجور", "اجور", "مكافآت", "مكافات"],
  "transport_expense": <String>["fuel", "transportation", "transport", "delivery", "وقود", "مواصلات", "نقل", "توصيل"],
  "maintenance_expense": <String>["maintenance", "صيانة"],
  "marketing_expense": <String>["advertising", "design", "social media", "promotions", "marketing", "إعلانات", "اعلانات", "تصميم", "تواصل اجتماعي", "عروض ترويجية", "تسويق"],
  "office_expense": <String>["stationery", "printing", "cleaning", "supplies", "packaging", "furniture", "قرطاسية", "طباعة", "تنظيف", "مستلزمات", "تغليف", "أثاث", "اثاث"],
  "bank_fees": <String>["bank fees", "bank fee", "رسوم بنكية"],
  "general_expense": <String>["unknown expense"],
};

const _accountByRole = <String, String>{
  "rent_expense": "acc_rent_expense",
  "electricity_expense": "acc_electricity_expense",
  "water_expense": "acc_water_expense",
  "telecom_expense": "acc_telecom_expense",
  "payroll_expense": "acc_payroll_expense",
  "transport_expense": "acc_transport_expense",
  "maintenance_expense": "acc_maintenance_expense",
  "marketing_expense": "acc_marketing_expense",
  "office_expense": "acc_office_expense",
  "bank_fees": "acc_bank_fees",
  "general_expense": "acc_general_expenses",
};

Expense _expense(String id, String title, {String category = 'General',
    double amount = 20, String status = 'Posted'}) {
  final date = DateTime.utc(2026, 8, 20, 0, 5);
  return Expense(id: id, title: title, category: category, amount: amount,
    date: date, notes: 'audit fixture', status: status, createdAt: date,
    updatedAt: date, deviceId: 'dev-1', storeId: 'store-1', branchId: 'main',
    lastModifiedByDeviceId: 'dev-1');
}

Future<VentioDriftDatabase> _open() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  await AccountingService.updateDefaultVatRatePercent(0,
      authorization: TestBusinessSessionContext());
  return db;
}

Future<void> _drawer(VentioDriftDatabase db) async {
  const date = '2026-08-20T00:00:00.000Z';
  await db.customInsert("""
    INSERT INTO cash_locations
      (id, code, name, type, account_id, current_balance, created_at, updated_at,
       store_id, branch_id, device_id)
    VALUES ('audit-drawer', 'AUD-D', 'Audit drawer', 'cash_drawer',
      'acc_cash', 100, ?, ?, 'store-1', 'main', 'dev-1')
  """, variables: const <Variable<Object>>[Variable<String>(date), Variable<String>(date)]);
  await db.customInsert("""
    INSERT INTO cash_drawer_sessions
      (id, drawer_no, cash_location_id, opened_at, status, opening_balance,
       expected_cash, store_id, branch_id)
    VALUES ('audit-shift', 'AUD-S', 'audit-drawer', ?, 'open', 100, 100, 'store-1', 'main')
  """, variables: const <Variable<Object>>[Variable<String>(date)]);
}

Future<List<Map<String, Object?>>> _lines(VentioDriftDatabase db, String id) async {
  final rows = await db.customSelect("""
    SELECT jl.account_id, jl.debit, jl.credit
    FROM journal_lines jl JOIN journal_entries je ON je.id = jl.entry_id
    WHERE je.reference_type = 'expense' AND je.reference_id = ?
      AND je.status = 'posted' AND je.deleted_at = ''
    ORDER BY jl.line_no
  """, variables: <Variable<Object>>[Variable<String>(id)]).get();
  return rows.map((r) => Map<String, Object?>.from(r.data)).toList();
}

Future<double> _balance(VentioDriftDatabase db) async {
  final row = await db.customSelect(
    "SELECT current_balance FROM cash_locations WHERE id = 'audit-drawer'"
  ).getSingle();
  return (row.data['current_balance'] as num).toDouble();
}

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  for (final group in _aliasesByRole.entries) {
    for (final alias in group.value) {
      test('expense role: $alias', () {
        final expense = _expense('role', '  ${alias.toUpperCase()}  ');
        expect(AccountingService.expenseAccountRoleKeyForReport(expense), group.key);
      });
    }
  }

  for (final row in <List<String>>[
    ['marketing', 'marketing_expense'], ['تسويق', 'marketing_expense'],
    ['vehicles', 'transport_expense'], ['مركبات', 'transport_expense'],
    ['office', 'office_expense'], ['مكتب', 'office_expense'],
    ['unrecognized', 'general_expense'],
  ]) {
    test('expense category fallback: ${row.first}', () {
      expect(AccountingService.expenseAccountRoleKeyForReport(
          _expense('fallback', 'custom subtype', category: row.first)), row.last);
    });
  }

  test('explicit subtype takes priority over category fallback', () {
    expect(AccountingService.expenseAccountRoleKeyForReport(
        _expense('priority', 'rent', category: 'marketing')), 'rent_expense');
  });

  for (final group in _aliasesByRole.entries) {
    for (final payment in <String>['credit', 'cash', 'partial']) {
      test('expense posting ${group.key} / $payment', () async {
        final db = await _open();
        addTearDown(db.close);
        await _drawer(db);
        final expense = _expense('audit-expense', group.value.first);
        if (payment == 'credit') {
          await AccountingService.recordExpenseOnCredit(expense);
        } else if (payment == 'partial') {
          await AccountingService.recordExpense(expense, cashPaidAmount: 7.5);
        } else {
          await AccountingService.recordExpense(expense);
        }
        final lines = await _lines(db, expense.id);
        final expectedAccount = _accountByRole[group.key]!;
        double debit(String account) => lines.where((r) => r['account_id'] == account)
            .fold(0.0, (sum, r) => sum + (r['debit'] as num).toDouble());
        double credit(String account) => lines.where((r) => r['account_id'] == account)
            .fold(0.0, (sum, r) => sum + (r['credit'] as num).toDouble());
        final paid = payment == 'credit' ? 0.0 : payment == 'partial' ? 7.5 : 20.0;
        expect(debit(expectedAccount), 20);
        expect(credit(expectedAccount), 0);
        expect(credit('acc_cash'), paid);
        expect(credit('acc_suppliers'), 20 - paid);
        expect(lines.length, payment == 'partial' ? 3 : 2);
        expect(await _balance(db), 100 - paid);
        final outstanding = await AccountingService.readOutstandingCreditExpenseBalances();
        expect(outstanding[expense.id] ?? 0, 20 - paid);
      });
    }
  }

  test('cash expense without open drawer leaves no financial records', () async {
    final db = await _open();
    addTearDown(db.close);
    await expectLater(AccountingService.recordExpense(_expense('no-drawer', 'rent')),
        throwsA(isA<StateError>()));
    for (final table in <String>['expenses', 'journal_entries', 'cash_operations',
        'cash_ledger_transactions', 'account_transactions']) {
      final row = await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle();
      expect((row.data['n'] as num).toInt(), 0, reason: table);
    }
  });

  test('replaying one posted cash expense keeps one financial effect', () async {
    final db = await _open();
    addTearDown(db.close);
    await _drawer(db);
    final expense = _expense('audit-expense-replay', 'rent', amount: 20);

    await AccountingService.recordExpense(expense);
    final balanceAfterFirst = await _balance(db);
    await AccountingService.recordExpense(expense);

    final journal = await db.customSelect(
      "SELECT COUNT(*) AS n FROM journal_entries "
      "WHERE reference_type = 'expense' AND reference_id = ? "
      "AND status = 'posted' AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(expense.id)],
    ).getSingle();
    final cashOperations = await db.customSelect(
      "SELECT COUNT(*) AS n FROM cash_operations "
      "WHERE idempotency_key = ? AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>('expense:${expense.id}')],
    ).getSingle();
    final cashRows = await db.customSelect(
      "SELECT COUNT(*) AS n FROM cash_ledger_transactions "
      "WHERE reference_type = 'expense' AND reference_id = ? "
      "AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(expense.id)],
    ).getSingle();

    expect(journal.read<int>('n'), 1);
    expect(cashOperations.read<int>('n'), 1);
    expect(cashRows.read<int>('n'), 1);
    expect(balanceAfterFirst, 80);
    expect(await _balance(db), 80);
  });

  for (final status in <String>['Draft', 'Cancelled']) {
    test('non-posted expense $status has no financial effects', () async {
      final db = await _open();
      addTearDown(db.close);
      await _drawer(db);
      await AccountingService.recordExpense(_expense('inactive', 'rent', status: status));
      expect(await _balance(db), 100);
      final row = await db.customSelect(
          "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_id = 'inactive'").getSingle();
      expect((row.data['n'] as num).toInt(), 0);
    });
  }

  for (final amount in <double>[0, -1]) {
    test('non-positive expense $amount has no financial effects', () async {
      final db = await _open();
      addTearDown(db.close);
      await _drawer(db);
      await AccountingService.recordExpense(_expense('invalid', 'rent', amount: amount));
      expect(await _balance(db), 100);
      final row = await db.customSelect(
          "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_id = 'invalid'").getSingle();
      expect((row.data['n'] as num).toInt(), 0);
    });
  }
}
