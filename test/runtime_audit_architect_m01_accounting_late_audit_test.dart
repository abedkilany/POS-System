import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  late VentioDriftDatabase db;
  late int notifications;

  setUp(() async {
    db = VentioDriftDatabase(NativeDatabase.memory());
    SqliteMigrationManager.useDatabaseForTesting(db);
    await db.initializeFoundation();
    notifications = 0;
    AccountingService.setMutationListener(() => notifications++);
  });

  tearDown(() async {
    AccountingService.setMutationListener(null);
    await SqliteMigrationManager.resetForTesting();
  });

  Future<List<Map<String, Object?>>> rows(String table) async =>
      (await db.customSelect('SELECT * FROM $table ORDER BY rowid').get())
          .map((row) => Map<String, Object?>.from(row.data))
          .toList();

  Future<void> rejectAuditAndRetry({
    required String table,
    required String action,
    required Future<void> Function() operation,
  }) async {
    final before = await rows(table);
    final auditBefore = await rows('accounting_audit_log');
    final notificationsBefore = notifications;
    await db.customStatement("""
      CREATE TRIGGER m01_late_audit_abort
      BEFORE INSERT ON accounting_audit_log
      WHEN NEW.action = '$action'
      BEGIN SELECT RAISE(ABORT, 'M01 audit abort'); END
      """);
    try {
      await expectLater(operation(), throwsA(predicate<Object>(
          (error) => error.toString().contains('M01 audit abort'))));
      expect(await rows(table), before);
      expect(await rows('accounting_audit_log'), auditBefore);
      expect(notifications, notificationsBefore);
    } finally {
      await db.customStatement('DROP TRIGGER m01_late_audit_abort');
    }
    await operation();
    final after = await rows(table);
    final auditAfter = await rows('accounting_audit_log');
    expect(after, isNot(equals(before)));
    expect(auditAfter.length, auditBefore.length + 1);
    expect(auditAfter.where((row) => row['action'] == action).length,
        auditBefore.where((row) => row['action'] == action).length + 1);
    expect(notifications, notificationsBefore + 1);
  }

  Future<String> seedAccount() async {
    final account = await AccountingService.createAccount(
        code: '987654', name: 'M01 atomic account',
        type: 'asset', normalBalance: 'debit');
    return account.id;
  }

  test('AUD-T01C-M01-ACC001 create account rolls back on audit abort', () async {
    await rejectAuditAndRetry(
      table: 'accounts', action: 'create_account',
      operation: () async { await seedAccount(); },
    );
  });

  test('AUD-T01C-M01-ACC002 edit account rolls back on audit abort', () async {
    final id = await seedAccount();
    await rejectAuditAndRetry(
      table: 'accounts', action: 'update_account',
      operation: () => AccountingService.updateAccount(
          accountId: id, code: '987654', name: 'Renamed account',
          type: 'asset', normalBalance: 'debit'),
    );
    expect((await AccountingService.listAccounts()).singleWhere((a) => a.id == id).name,
        'Renamed account');
  });

  test('AUD-T01C-M01-ACC003 deactivate and activate roll back on audit abort', () async {
    final id = await seedAccount();
    await rejectAuditAndRetry(
      table: 'accounts', action: 'deactivate_account',
      operation: () => AccountingService.setAccountActive(accountId: id, active: false),
    );
    expect((await AccountingService.listAccounts()).any((a) => a.id == id), isFalse);
    await rejectAuditAndRetry(
      table: 'accounts', action: 'activate_account',
      operation: () => AccountingService.setAccountActive(accountId: id, active: true),
    );
    expect((await AccountingService.listAccounts()).any((a) => a.id == id), isTrue);
  });

  test('AUD-T01C-M01-ACC004 soft delete account rolls back on audit abort', () async {
    final id = await seedAccount();
    await rejectAuditAndRetry(
      table: 'accounts', action: 'delete_account',
      operation: () => AccountingService.deleteAccount(id),
    );
    expect((await AccountingService.listAccounts(activeOnly: false)).any((a) => a.id == id), isFalse);
  });

  test('AUD-T01C-M01-ACC011 cheque creation rolls back on audit abort', () async {
    for (final direction in ['received', 'issued']) {
      await rejectAuditAndRetry(
        table: 'cheques', action: 'create_cheque',
        operation: () => AccountingService.createCheque(
          chequeNo: 'M01-$direction', direction: direction,
          partyType: direction == 'received' ? 'customer' : 'supplier',
          partyId: 'm01-$direction', partyName: 'M01 party', bankName: 'Test bank',
          dueDate: DateTime.utc(2040, 2, 1), amount: 25,
        ),
      );
    }
  });

  test('AUD-T01C-M01-ACC015-021-022 both master data routes roll back on late audit abort', () async {
    for (final table in ['cost_centers', 'accounting_branches']) {
      await rejectAuditAndRetry(
        table: table, action: 'create_master_data',
        operation: () => AccountingService.createSimpleMasterData(
          table: table, code: 'M01-ATOMIC', name: 'M01 atomic master data',
        ),
      );
      expect((await rows(table)).where((row) => row['code'] == 'M01-ATOMIC').length, 1);
    }
  });

  test('AUD-T01C-M01-ACC020 period creation rolls back on late audit abort', () async {
    await rejectAuditAndRetry(
      table: 'accounting_periods', action: 'create_period',
      operation: () => AccountingService.createAccountingPeriod(
        name: 'M01 atomic period',
        startDate: DateTime.utc(2040, 2, 1),
        endDate: DateTime.utc(2040, 2, 29, 23, 59, 59),
        storeId: 'm01-store', branchId: 'm01-branch',
      ),
    );
  });

  test('AUD-T01C-M01-ACC020 reversed date rejected without mutation and ordered UTC range preserved', () async {
    final before = await rows('accounting_periods');
    final auditBefore = await rows('accounting_audit_log');
    final notificationsBefore = notifications;
    final start = DateTime.utc(2040, 2, 1);
    final end = DateTime.utc(2040, 2, 29, 23, 59, 59);
    await expectLater(AccountingService.createAccountingPeriod(
      name: 'M01 reversed', startDate: end, endDate: start,
    ), throwsArgumentError);
    expect(await rows('accounting_periods'), before);
    expect(await rows('accounting_audit_log'), auditBefore);
    expect(notifications, notificationsBefore);
    await AccountingService.createAccountingPeriod(
      name: 'M01 ordered', startDate: start, endDate: end,
    );
    final after = await rows('accounting_periods');
    final period = after.singleWhere((row) => row['name'] == 'M01 ordered');
    expect(after.length, before.length + 1);
    expect(period['start_date'], start.toIso8601String());
    expect(period['end_date'], end.toIso8601String());
    expect((await rows('accounting_audit_log')).length, auditBefore.length + 1);
    expect(notifications, notificationsBefore + 1);
  });
}
