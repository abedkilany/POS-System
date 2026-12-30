import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

Future<String> _createLocation(
  VentioDriftDatabase database, {
  required String name,
  required String type,
  required String code,
}) async {
  await AccountingService.createCashLocation(
    name: name,
    type: type,
    code: code,
  );
  final row = await database.customSelect(
    "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = ''",
    variables: <Variable<Object>>[Variable<String>(code)],
  ).getSingle();
  return row.read<String>('id');
}

Future<double> _balance(
  VentioDriftDatabase database,
  String locationId,
) async {
  final row = await database.customSelect(
    'SELECT current_balance FROM cash_locations WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(locationId)],
  ).getSingle();
  return row.read<double>('current_balance');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'reversing a closed shift compensates its reconciliation and deposit while retaining the closed session',
    () async {
      final fixture = await M03Fixture.open();
      final database = fixture.database;
      final authorization = fixture.store;
      final identity = authorization.runtime.identity;
      final vaultId = await _createLocation(
        database,
        name: 'R17 CSH-002 vault',
        type: 'main_vault',
        code: 'R17-A01-W1-CSH002-VAULT',
      );
      final drawerId = await _createLocation(
        database,
        name: 'R17 CSH-002 drawer',
        type: 'cash_drawer',
        code: 'R17-A01-W1-CSH002-DRAWER',
      );
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: vaultId,
        amount: 100,
      );
      await AccountingService.openCashDrawer(
        authorization: authorization,
        drawerNo: 'R17-A01-W1-CSH002-DRAWER',
        openingBalance: 100,
        cashLocationId: drawerId,
        fundingLocationId: vaultId,
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: identity.deviceId,
      );
      final opened = await database.customSelect(
        "SELECT id FROM cash_drawer_sessions "
        "WHERE cash_location_id = ? AND status = 'open'",
        variables: <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      final sessionId = opened.read<String>('id');

      await AccountingService.closeCashDrawer(
        authorization: authorization,
        sessionId: sessionId,
        countedCash: 92,
        depositToLocationId: vaultId,
      );
      expect(await _balance(database, drawerId), 0);
      expect(await _balance(database, vaultId), 92);

      final closeTransfer = await database.customSelect(
        "SELECT id FROM cash_transfers WHERE "
        "idempotency_key = ? AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>('shift_close_transfer:$sessionId'),
        ],
      ).getSingle();
      final transferId = closeTransfer.read<String>('id');
      Future<void> compensate() => AccountingService.reverseDrawerCloseWithDeposit(
        authorization: authorization,
        sessionId: sessionId,
        reason: 'Compensate the close deposit and count difference together',
      );

      await database.customStatement('''
        CREATE TEMP TRIGGER csh002_fail_reconciliation
        BEFORE INSERT ON cash_ledger_transactions
        WHEN NEW.reference_type = 'cash_reconciliation_reversal'
        BEGIN SELECT RAISE(ABORT, 'CSH-002 late reconciliation failure'); END
      ''');
      await expectLater(
        compensate(),
        throwsA(predicate<Object>(
          (error) => error.toString().contains('CSH-002 late reconciliation failure'),
        )),
      );
      expect(await _balance(database, drawerId), 0);
      expect(await _balance(database, vaultId), 92);
      final rolledBack = await database.customSelect(
        "SELECT status FROM journal_entries WHERE reference_type = 'cash_transfer' "
        'AND reference_id = ?',
        variables: [Variable(transferId)],
      ).getSingle();
      expect(rolledBack.read<String>('status'), 'posted');
      await database.customStatement('DROP TRIGGER csh002_fail_reconciliation');

      await compensate();
      await expectLater(compensate(), throwsStateError);
      expect(await _balance(database, drawerId), 100);
      expect(await _balance(database, vaultId), 0);

      final session = await database.customSelect(
        'SELECT status, counted_cash, difference FROM cash_drawer_sessions '
        'WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sessionId)],
      ).getSingle();
      expect(session.read<String>('status'), 'closed');
      expect(session.read<double>('counted_cash'), 92);
      expect(session.read<double>('difference'), -8);

      final transfer = await database.customSelect(
        'SELECT status FROM cash_transfers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(transferId)],
      ).getSingle();
      expect(transfer.read<String>('status'), 'void');

      final cashRows = await database.customSelect(
        '''SELECT reference_type, reference_id, direction, amount,
                  COALESCE(reversal_of_id, '') AS reversal_of_id
           FROM cash_ledger_transactions
           WHERE reference_id IN (?, ?) AND deleted_at = ''
           ORDER BY reference_type, reversal_of_id''',
        variables: <Variable<Object>>[
          Variable<String>(sessionId),
          Variable<String>(transferId),
        ],
      ).get();
      expect(
        cashRows.where((row) => row.read<String>('reversal_of_id').isEmpty),
        hasLength(3),
      );
      expect(
        cashRows.where((row) => row.read<String>('reversal_of_id').isNotEmpty),
        hasLength(3),
      );

      final journals = await database.customSelect(
        '''SELECT status, COALESCE(reversed_entry_id, '') AS reversed_entry_id,
                  reference_id
           FROM journal_entries
           WHERE reference_type IN ('cash_reconciliation',
                                    'cash_reconciliation_reversal')
             AND reference_id = ? AND deleted_at = ''
           ORDER BY reversed_entry_id''',
        variables: <Variable<Object>>[
          Variable<String>(sessionId),
        ],
      ).get();
      expect(journals.where((row) => row.read<String>('reversed_entry_id').isEmpty),
          hasLength(1));
      expect(
        journals.where((row) => row.read<String>('reversed_entry_id').isNotEmpty),
        hasLength(1),
      );
      expect(
        journals.any((row) => row.read<String>('status') == 'reversed'),
        isTrue,
      );
      expect(
        journals.any((row) => row.read<String>('status') == 'posted'),
        isTrue,
      );
      final journalBalances = await database.customSelect(
        '''SELECT jl.account_id, SUM(jl.debit - jl.credit) AS net
           FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
           WHERE je.reference_id = ? AND je.reference_type IN
             ('cash_reconciliation', 'cash_reconciliation_reversal')
             AND je.deleted_at = ''
           GROUP BY jl.account_id''',
        variables: <Variable<Object>>[Variable<String>(sessionId)],
      ).get();
      expect(journalBalances, hasLength(2));
      expect(
        journalBalances.every(
          (row) => row.read<num>('net').toDouble().abs() < 0.01,
        ),
        isTrue,
      );
      final closeAudit = await database.customSelect(
        '''SELECT COUNT(*) AS count FROM accounting_audit_log
           WHERE entity_type = 'cash_drawer' AND entity_id = ?
             AND action = 'close_cash_drawer' ''',
        variables: <Variable<Object>>[Variable<String>(sessionId)],
      ).getSingle();
      expect(closeAudit.read<int>('count'), 1);
    },
  );
}
