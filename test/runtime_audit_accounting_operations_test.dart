import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';

Future<VentioDriftDatabase> _openDb() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

Future<String> _createCashLocation(
  VentioDriftDatabase db, {
  required String name,
  required String type,
  required String code,
  bool isDefault = false,
}) async {
  await AccountingService.createCashLocation(
    name: name,
    type: type,
    code: code,
    isDefault: isDefault,
  );
  final row = await db.customSelect(
    'SELECT id FROM cash_locations WHERE code = ? AND deleted_at = \'\' LIMIT 1',
    variables: <Variable<Object>>[Variable<String>(code.toUpperCase())],
  ).getSingle();
  return row.data['id']!.toString();
}

Future<String> _createCheque(
  VentioDriftDatabase db,
  String chequeNo,
) async {
  await AccountingService.createCheque(
    chequeNo: chequeNo,
    direction: 'received',
    partyType: 'supplier',
    partyId: 'supplier-1',
    partyName: 'Test Supplier',
    bankName: 'Test Bank',
    dueDate: DateTime.utc(2026, 9, 1),
    amount: 40.25,
    notes: 'received for testing',
    storeId: 'store-1',
    branchId: 'main',
  );
  final row = await db.customSelect(
    'SELECT id FROM cheques WHERE cheque_no = ? LIMIT 1',
    variables: <Variable<Object>>[Variable<String>(chequeNo)],
  ).getSingle();
  return row.data['id']!.toString();
}

void main() {
  late VentioDriftDatabase db;

  setUp(() async {
    db = await _openDb();
  });

  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'cash location creation links a ledger account and replaces defaults only within its type',
    () async {
      await _createCashLocation(
        db,
        name: ' Main Vault ',
        type: 'main_vault',
        code: 'vault-a',
        isDefault: true,
      );
      await _createCashLocation(
        db,
        name: 'Secondary Vault',
        type: 'main_vault',
        code: 'vault-b',
        isDefault: true,
      );
      await _createCashLocation(
        db,
        name: 'Operating Bank',
        type: 'bank',
        code: 'bank-a',
        isDefault: true,
      );

      final vaults = await db.customSelect(
        "SELECT code, name, account_id, is_default FROM cash_locations WHERE type = 'main_vault' AND deleted_at = '' ORDER BY code",
      ).get();
      expect(vaults, hasLength(2));
      expect(vaults.first.data['name'], 'Main Vault');
      expect(vaults.first.data['is_default'], 0);
      expect(vaults.last.data['is_default'], 1);
      for (final row in vaults) {
        final account = await db.customSelect(
          'SELECT id FROM accounts WHERE id = ? AND deleted_at = \'\' LIMIT 1',
          variables: <Variable<Object>>[
            Variable<String>(row.data['account_id'].toString()),
          ],
        ).getSingleOrNull();
        expect(account, isNotNull);
      }

      final bank = await db.customSelect(
        "SELECT is_default FROM cash_locations WHERE type = 'bank' AND deleted_at = ''",
      ).getSingle();
      expect(bank.data['is_default'], 1);

      await expectLater(
        AccountingService.createCashLocation(
          name: '   ',
          type: 'main_vault',
          code: 'invalid-vault',
        ),
        throwsA(isA<ArgumentError>()),
      );
      final invalid = await db.customSelect(
        "SELECT COUNT(*) AS count FROM cash_locations WHERE code = 'INVALID-VAULT'",
      ).getSingle();
      expect(invalid.data['count'], 0);
    },
  );

  test(
    'opening balance posts a balanced owner-capital entry once and updates the cash location',
    () async {
      final locationId = await _createCashLocation(
        db,
        name: 'Opening Balance Vault',
        type: 'main_vault',
        code: 'opening-vault',
      );

      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: locationId,
        amount: 125.5,
        storeId: 'store-1',
        branchId: 'main',
        createdBy: 'tester',
        notes: 'Opening cash',
      );

      final location = await db.customSelect(
        'SELECT current_balance, account_id FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(locationId)],
      ).getSingle();
      expect((location.data['current_balance'] as num).toDouble(), 125.5);

      final lines = await db.customSelect(
        '''
        SELECT jl.account_id, SUM(jl.debit) AS debit, SUM(jl.credit) AS credit
        FROM journal_lines jl
        JOIN journal_entries je ON je.id = jl.entry_id
        WHERE je.reference_type = 'opening_balance'
          AND je.reference_id = ?
          AND je.status = 'posted'
          AND je.deleted_at = ''
        GROUP BY jl.account_id
        ''',
        variables: <Variable<Object>>[
          Variable<String>('opening-balance-' + locationId),
        ],
      ).get();
      expect(lines, hasLength(2));
      final totalDebit = lines.fold<double>(
        0,
        (sum, row) => sum + (row.data['debit'] as num).toDouble(),
      );
      final totalCredit = lines.fold<double>(
        0,
        (sum, row) => sum + (row.data['credit'] as num).toDouble(),
      );
      expect(totalDebit, 125.5);
      expect(totalCredit, 125.5);
      expect(
        lines.any((row) => row.data['account_id'] == location.data['account_id']),
        isTrue,
      );
      final ownerCapitalAccount =
          await AccountingService.resolveAccountRole('owner_capital');
      expect(
        lines.any((row) =>
            row.data['account_id'] == ownerCapitalAccount &&
            row.data['credit'] == 125.5),
        isTrue,
      );

      await expectLater(
        AccountingService.recordOpeningCashLocationBalance(
          cashLocationId: locationId,
          amount: 125.5,
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        AccountingService.recordOpeningCashLocationBalance(
          cashLocationId: locationId,
          amount: 0,
        ),
        throwsA(isA<ArgumentError>()),
      );
      final entries = await db.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'opening_balance' AND reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>('opening-balance-' + locationId),
        ],
      ).getSingle();
      expect(entries.data['count'], 1);
    },
  );

  test(
    'payment account default is exclusive per payment type',
    () async {
      await AccountingService.createPaymentAccount(
        name: 'Primary Bank',
        type: 'bank',
        accountId: 'acc_cash',
        isDefault: true,
      );
      await AccountingService.createPaymentAccount(
        name: 'Cash Method',
        type: 'cash',
        accountId: 'acc_cash',
        isDefault: true,
      );
      await AccountingService.createPaymentAccount(
        name: 'Replacement Bank',
        type: 'bank',
        accountId: 'acc_cash',
        isDefault: true,
      );

      final banks = await db.customSelect(
        "SELECT name, is_default, account_id FROM payment_accounts WHERE type = 'bank' AND deleted_at = '' ORDER BY name",
      ).get();
      expect(banks, hasLength(2));
      expect(banks.first.data['is_default'], 0);
      expect(banks.last.data['is_default'], 1);
      expect(banks.last.data['account_id'], 'acc_cash');

      final cash = await db.customSelect(
        "SELECT name, is_default FROM payment_accounts WHERE type = 'cash' AND deleted_at = ''",
      ).getSingle();
      expect(cash.data['is_default'], 1);
    },
  );

  test(
    'cheque creation records a pending issued cheque and rejects non-positive amounts',
    () async {
      await AccountingService.createCheque(
        chequeNo: 'CHQ-ISSUED-1',
        direction: 'issued',
        partyType: 'supplier',
        partyId: 'supplier-1',
        partyName: 'Test Supplier',
        bankName: 'Test Bank',
        dueDate: DateTime.utc(2026, 9, 15),
        amount: 62.5,
        storeId: 'store-1',
        branchId: 'main',
      );

      final cheque = await db.customSelect(
        "SELECT direction, amount, status, party_id, due_date, store_id, branch_id FROM cheques WHERE cheque_no = 'CHQ-ISSUED-1'",
      ).getSingle();
      expect(cheque.data['direction'], 'issued');
      expect((cheque.data['amount'] as num).toDouble(), 62.5);
      expect(cheque.data['status'], 'pending');
      expect(cheque.data['party_id'], 'supplier-1');
      expect(cheque.data['due_date'], DateTime.utc(2026, 9, 15).toIso8601String());
      expect(cheque.data['store_id'], 'store-1');
      expect(cheque.data['branch_id'], 'main');

      await expectLater(
        AccountingService.createCheque(
          chequeNo: 'CHQ-ZERO',
          direction: 'issued',
          partyType: 'supplier',
          partyId: 'supplier-1',
          partyName: 'Test Supplier',
          bankName: 'Test Bank',
          dueDate: DateTime.utc(2026, 9, 15),
          amount: 0,
        ),
        throwsA(isA<ArgumentError>()),
      );
      final rejected = await db.customSelect(
        "SELECT COUNT(*) AS count FROM cheques WHERE cheque_no = 'CHQ-ZERO'",
      ).getSingle();
      expect(rejected.data['count'], 0);
    },
  );

  test(
    'settling a cheque changes only a pending cheque and is safe to retry',
    () async {
      final chequeId = await _createCheque(db, 'CHQ-SETTLE-1');

      await AccountingService.settleCheque(
        chequeId: chequeId,
        settledBy: 'cashier-1',
      );
      await AccountingService.settleCheque(
        chequeId: chequeId,
        settledBy: 'cashier-1',
      );
      await AccountingService.bounceCheque(
        chequeId: chequeId,
        reason: 'must not replace cleared status',
      );

      final row = await db.customSelect(
        'SELECT status, notes FROM cheques WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).getSingle();
      expect(row.data['status'], 'cleared');
      expect(row.data['notes'], 'received for testing');
    },
  );

  test(
    'bouncing a cheque records the reason once and prevents a later settlement',
    () async {
      final chequeId = await _createCheque(db, 'CHQ-BOUNCE-1');

      await AccountingService.bounceCheque(
        chequeId: chequeId,
        reason: 'signature mismatch',
        actor: 'cashier-1',
      );
      await AccountingService.bounceCheque(
        chequeId: chequeId,
        reason: 'duplicate call',
        actor: 'cashier-1',
      );
      await AccountingService.settleCheque(
        chequeId: chequeId,
        settledBy: 'cashier-1',
      );

      final row = await db.customSelect(
        'SELECT status, notes FROM cheques WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).getSingle();
      expect(row.data['status'], 'bounced');
      expect(
        row.data['notes'],
        'received for testing\nBounced: signature mismatch',
      );
    },
  );

  test(
    'accounting master data accepts cost centers and branches and rejects other tables',
    () async {
      await AccountingService.createSimpleMasterData(
        table: 'cost_centers',
        code: ' cc-01 ',
        name: ' Main Cost Center ',
      );
      await AccountingService.createSimpleMasterData(
        table: 'accounting_branches',
        code: ' br-01 ',
        name: ' North Branch ',
      );

      final costCenter = await db.customSelect(
        "SELECT code, name, is_active FROM cost_centers WHERE code = 'CC-01'",
      ).getSingle();
      expect(costCenter.data['code'], 'CC-01');
      expect(costCenter.data['name'], 'Main Cost Center');
      expect(costCenter.data['is_active'], 1);

      final branch = await db.customSelect(
        "SELECT code, name, is_active FROM accounting_branches WHERE code = 'BR-01'",
      ).getSingle();
      expect(branch.data['code'], 'BR-01');
      expect(branch.data['name'], 'North Branch');
      expect(branch.data['is_active'], 1);

      await expectLater(
        AccountingService.createSimpleMasterData(
          table: 'accounting_periods',
          code: 'INVALID',
          name: 'Unsupported master data',
        ),
        throwsA(isA<ArgumentError>()),
      );
      final invalid = await db.customSelect(
        "SELECT COUNT(*) AS count FROM accounting_periods WHERE name = 'Unsupported master data'",
      ).getSingle();
      expect(invalid.data['count'], 0);
    },
  );

  test(
    'accounting period creation persists normalized name, UTC bounds and organizational scope',
    () async {
      final start = DateTime.utc(2026, 1, 1);
      final end = DateTime.utc(2026, 12, 31, 23, 59, 59);
      await AccountingService.createAccountingPeriod(
        name: ' Fiscal 2026 ',
        startDate: start,
        endDate: end,
        createdBy: 'controller',
        storeId: 'store-1',
        branchId: 'main',
      );

      final row = await db.customSelect(
        "SELECT name, start_date, end_date, status, store_id, branch_id FROM accounting_periods WHERE name = 'Fiscal 2026'",
      ).getSingle();
      expect(row.data['name'], 'Fiscal 2026');
      expect(row.data['start_date'], start.toIso8601String());
      expect(row.data['end_date'], end.toIso8601String());
      expect(row.data['status'], 'open');
      expect(row.data['store_id'], 'store-1');
      expect(row.data['branch_id'], 'main');
    },
  );

  test(
    'period close rejects an unbalanced trial balance and is retryable after correction',
    () async {
      await AccountingService.createAccountingPeriod(
        name: 'Close guard test',
        startDate: DateTime.utc(2026, 1, 1),
        endDate: DateTime.utc(2026, 1, 31, 23, 59, 59),
      );
      final period = await db.customSelect(
        "SELECT id FROM accounting_periods WHERE name = 'Close guard test'",
      ).getSingle();
      final periodId = period.data['id'].toString();

      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.utc(2026, 1, 15),
          referenceType: 'period_close_guard',
          referenceId: 'imbalance-1',
          description: 'Test period close guard',
          lines: <JournalLineDraft>[
            const JournalLineDraft(
              accountId: 'acc_rent_expense',
              debit: 10,
              credit: 0,
            ),
            const JournalLineDraft(
              accountId: 'acc_cash',
              debit: 0,
              credit: 10,
            ),
          ],
        ),
      );
      final entry = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'period_close_guard' AND reference_id = 'imbalance-1' AND deleted_at = ''",
      ).getSingle();
      final entryId = entry.data['id'].toString();

      await db.customUpdate(
        "UPDATE journal_lines SET debit = debit + 1 WHERE entry_id = ? AND account_id = 'acc_rent_expense'",
        variables: <Variable<Object>>[Variable<String>(entryId)],
      );
      await expectLater(
        AccountingService.closeAccountingPeriod(
          periodId: periodId,
          closedBy: 'controller',
        ),
        throwsA(isA<StateError>()),
      );
      var periodState = await db.customSelect(
        'SELECT status FROM accounting_periods WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(periodId)],
      ).getSingle();
      expect(periodState.data['status'], 'open');

      await db.customUpdate(
        "UPDATE journal_lines SET debit = 10 WHERE entry_id = ? AND account_id = 'acc_rent_expense'",
        variables: <Variable<Object>>[Variable<String>(entryId)],
      );
      await AccountingService.closeAccountingPeriod(
        periodId: periodId,
        closedBy: 'controller',
      );
      await AccountingService.closeAccountingPeriod(
        periodId: periodId,
        closedBy: 'second-call',
      );

      periodState = await db.customSelect(
        'SELECT status, closed_by FROM accounting_periods WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(periodId)],
      ).getSingle();
      expect(periodState.data['status'], 'closed');
      expect(periodState.data['closed_by'], 'controller');
      await AccountingService.closeAccountingPeriod(periodId: 'missing-period');
    },
  );
  test(
    'cash drawer link is exclusive per device and unlink clears the assignment',
    () async {
      final firstId = await _createCashLocation(
        db,
        name: 'Front Drawer',
        type: 'cash_drawer',
        code: 'front-drawer',
      );
      final secondId = await _createCashLocation(
        db,
        name: 'Backup Drawer',
        type: 'cash_drawer',
        code: 'backup-drawer',
      );
      final vaultId = await _createCashLocation(
        db,
        name: 'Main Vault',
        type: 'main_vault',
        code: 'main-vault-link-check',
      );

      await AccountingService.linkCashDrawerToDevice(
        cashLocationId: firstId,
        deviceId: ' device-1 ',
        branchId: ' branch-a ',
      );
      var first = await db.customSelect(
        'SELECT device_id, branch_id FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(firstId)],
      ).getSingle();
      expect(first.data['device_id'], 'device-1');
      expect(first.data['branch_id'], 'branch-a');

      await AccountingService.linkCashDrawerToDevice(
        cashLocationId: secondId,
        deviceId: 'device-1',
        branchId: 'branch-b',
      );
      first = await db.customSelect(
        'SELECT device_id, branch_id FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(firstId)],
      ).getSingle();
      final second = await db.customSelect(
        'SELECT device_id, branch_id FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(secondId)],
      ).getSingle();
      expect(first.data['device_id'], '');
      expect(second.data['device_id'], 'device-1');
      expect(second.data['branch_id'], 'branch-b');

      await expectLater(
        AccountingService.linkCashDrawerToDevice(
          cashLocationId: vaultId,
          deviceId: 'device-2',
        ),
        throwsA(isA<StateError>()),
      );
      await AccountingService.unlinkCashDrawerFromDevice(deviceId: 'device-1');
      final unlinked = await db.customSelect(
        'SELECT device_id FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(secondId)],
      ).getSingle();
      expect(unlinked.data['device_id'], '');
    },
  );

}
