import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

// Static fixture only. Execution remains NOT_RUN.
const _acc012RuntimeGate = 'NOT_RUN';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ACC-012 posts direction-aware cheque settlement once and reverses in an open period', () async {
    final fixture = await M03Fixture.open();
    final db = fixture.database;
    await db.customInsert('''
      INSERT INTO accounting_periods
        (id, name, start_date, end_date, status, created_at, updated_at,
         store_id, branch_id)
      VALUES ('acc012-open-period', 'ACC-012 open', '2000-01-01', '2099-12-31',
              'open', '2026-08-19', '2026-08-19', ?, ?)
      ''', variables: <Variable<Object>>[
      Variable<String>(fixture.store.runtime.identity.storeId),
      Variable<String>(fixture.store.runtime.identity.branchId),
    ]);

    for (final roleKey in const <String>[
      'bank',
      'accounts_receivable',
      'accounts_payable',
    ]) {
      final seeded = await db.customSelect(
        'SELECT account_id FROM accounting_settings WHERE key = ?',
        variables: <Variable<Object>>[
          Variable<String>('role_${roleKey}_account_id'),
        ],
      ).getSingle();
      final seededAccountId = seeded.read<String>('account_id');
      expect(seededAccountId, isNotEmpty);
      final active = await db.customSelect(
        "SELECT id FROM accounts WHERE id = ? AND deleted_at = '' "
        'AND is_active = 1 AND is_postable = 1',
        variables: <Variable<Object>>[Variable<String>(seededAccountId)],
      ).getSingleOrNull();
      expect(active, isNotNull);
    }

    await db.customUpdate(
      "DELETE FROM accounting_settings WHERE key = 'role_bank_account_id'",
    );
    await db.customInsert('''
      INSERT INTO cheques
        (id, cheque_no, direction, due_date, amount, status, created_at, updated_at,
         store_id, branch_id)
      VALUES ('acc012-unconfigured', 'ACC012-NO-ROLE', 'received', '2026-08-20',
              125.50, 'pending', '2026-08-19', '2026-08-19', ?, ?)
      ''', variables: <Variable<Object>>[
      Variable<String>(fixture.store.runtime.identity.storeId),
      Variable<String>(fixture.store.runtime.identity.branchId),
    ]);
    await expectLater(
      AccountingService.settleCheque(chequeId: 'acc012-unconfigured'),
      throwsA(isA<StateError>()),
    );
    final unconfigured = await db.customSelect(
      "SELECT status, settlement_entry_id FROM cheques WHERE id = 'acc012-unconfigured'",
    ).getSingle();
    expect(unconfigured.read<String>('status'), 'pending');
    expect(unconfigured.read<String>('settlement_entry_id'), isEmpty);

    // These are explicit user-role selections from active accounts already in
    // the fixture chart. The production path rejects missing role mappings.
    await AccountingService.updateAccountRole(
      roleKey: 'bank',
      accountId: 'acc_bank',
    );
    await AccountingService.updateAccountRole(
      roleKey: 'accounts_receivable',
      accountId: 'acc_customers',
    );
    await AccountingService.updateAccountRole(
      roleKey: 'accounts_payable',
      accountId: 'acc_suppliers',
    );

    Future<String> create(String direction, String number) async {
      await AccountingService.createCheque(
        chequeNo: number,
        direction: direction,
        partyType: direction == 'received' ? 'customer' : 'supplier',
        partyId: 'acc012-party-$direction',
        partyName: 'ACC-012 $direction party',
        bankName: 'Configured bank',
        dueDate: DateTime.utc(2026, 8, 20),
        amount: 125.50,
        storeId: fixture.store.runtime.identity.storeId,
        branchId: fixture.store.runtime.identity.branchId,
      );
      return (await db.customSelect(
        'SELECT id FROM cheques WHERE cheque_no = ?',
        variables: <Variable<Object>>[Variable<String>(number)],
      ).getSingle()).read<String>('id');
    }

    final receivedId = await create('received', 'ACC012-IN');
    final issuedId = await create('issued', 'ACC012-OUT');
    await AccountingService.settleCheque(chequeId: receivedId);
    await AccountingService.settleCheque(chequeId: receivedId);
    await AccountingService.settleCheque(chequeId: issuedId);

    Future<List<QueryRow>> lines(String chequeId) => db.customSelect(
          '''
          SELECT jl.account_id, jl.debit, jl.credit
          FROM cheques c
          JOIN journal_entries je ON je.id = c.settlement_entry_id
          JOIN journal_lines jl ON jl.entry_id = je.id
          WHERE c.id = ?
          ORDER BY jl.line_no
          ''',
          variables: <Variable<Object>>[Variable<String>(chequeId)],
        ).get();

    final receivedLines = await lines(receivedId);
    expect(receivedLines, hasLength(2));
    expect(receivedLines[0].read<String>('account_id'), 'acc_bank');
    expect(receivedLines[0].read<double>('debit'), 125.50);
    expect(receivedLines[1].read<String>('account_id'), 'acc_customers');
    expect(receivedLines[1].read<double>('credit'), 125.50);

    final issuedLines = await lines(issuedId);
    expect(issuedLines, hasLength(2));
    expect(issuedLines[0].read<String>('account_id'), 'acc_suppliers');
    expect(issuedLines[0].read<double>('debit'), 125.50);
    expect(issuedLines[1].read<String>('account_id'), 'acc_bank');
    expect(issuedLines[1].read<double>('credit'), 125.50);

    final postedCount = await db.customSelect(
      "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'cheque_settlement' AND reference_id = ?",
      variables: <Variable<Object>>[Variable<String>(receivedId)],
    ).getSingle();
    expect(postedCount.read<int>('count'), 1);

    final original = (await db.customSelect(
      'SELECT settlement_entry_id FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(receivedId)],
    ).getSingle()).read<String>('settlement_entry_id');
    await AccountingService.reverseChequeSettlement(
      chequeId: receivedId,
      reason: 'ACC-012 open-period correction',
    );
    final reversal = await db.customSelect(
      "SELECT id FROM journal_entries WHERE reference_type = 'cheque_settlement_reversal' "
      "AND reference_id = ? AND reversed_entry_id = ? AND status = 'posted' AND deleted_at = ''",
      variables: <Variable<Object>>[
        Variable<String>(receivedId),
        Variable<String>(original),
      ],
    ).getSingleOrNull();
    expect(reversal, isNotNull);
    final compensationLines = await db.customSelect(
      'SELECT account_id, debit, credit FROM journal_lines WHERE entry_id = ? ORDER BY line_no',
      variables: <Variable<Object>>[
        Variable<String>(reversal!.read<String>('id')),
      ],
    ).get();
    expect(compensationLines, hasLength(2));
    expect(compensationLines[0].read<String>('account_id'), 'acc_bank');
    expect(compensationLines[0].read<double>('credit'), 125.50);
    expect(compensationLines[1].read<String>('account_id'), 'acc_customers');
    expect(compensationLines[1].read<double>('debit'), 125.50);
    final receivedState = await db.customSelect(
      'SELECT status, settlement_entry_id FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(receivedId)],
    ).getSingle();
    expect(receivedState.read<String>('status'), 'cleared');
    expect(receivedState.read<String>('settlement_entry_id'), original);
    final originalJournal = await db.customSelect(
      'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(original)],
    ).getSingle();
    expect(originalJournal.read<String>('status'), 'posted');
    expect(originalJournal.read<String>('reversed_by_entry_id'), isEmpty);
    final originalLinesAfter = await lines(receivedId);
    expect(
      originalLinesAfter.map((row) => row.data).toList(),
      receivedLines.map((row) => row.data).toList(),
    );

    await expectLater(
      AccountingService.reverseChequeSettlement(
        chequeId: receivedId,
        reason: 'duplicate compensation must reject',
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      (await db.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries "
        "WHERE reference_type = 'cheque_settlement_reversal' AND reference_id = ?",
        variables: <Variable<Object>>[Variable<String>(receivedId)],
      ).getSingle()).read<int>('count'),
      1,
    );
    final effectiveCheque = (await AccountingService.listCheques())
        .singleWhere((item) => item.id == receivedId);
    expect(effectiveCheque.status, 'reversed');

    /* Original status and settlement pointer stay immutable. */
    final reversalRow = await db.customSelect(
      "SELECT id FROM journal_entries WHERE reversed_entry_id = ? "
      "AND status = 'posted' AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(original)],
    ).getSingleOrNull();
    expect(reversalRow, isNotNull);

    // Older cleared rows without a link remain historical and untouched.
    await db.customInsert(
      '''
      INSERT INTO cheques
        (id, cheque_no, direction, due_date, amount, status, created_at, updated_at, store_id, branch_id)
      VALUES ('acc012-historical', 'ACC012-OLD', 'received', '2020-01-01', 10,
              'cleared', '2020-01-01', '2020-01-01', ?, ?)
      ''',
      variables: <Variable<Object>>[
        Variable<String>(fixture.store.runtime.identity.storeId),
        Variable<String>(fixture.store.runtime.identity.branchId),
      ],
    );
    await AccountingService.reverseChequeSettlement(
      chequeId: 'acc012-historical',
      reason: 'must not infer historical posting',
    );
    final historical = await db.customSelect(
      'SELECT status, settlement_entry_id FROM cheques WHERE id = ?',
      variables: const <Variable<Object>>[Variable<String>('acc012-historical')],
    ).getSingle();
    expect(historical.read<String>('status'), 'cleared');
    expect(historical.read<String>('settlement_entry_id'), isEmpty);
    expect(_acc012RuntimeGate, 'NOT_RUN');

    await fixture.close();
  });
}
