import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-ACC011-REVERSAL
  test('bounced cheque preserves the created record and its reversal reason',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await AccountingService.createCheque(
      chequeNo: 'M01-W3-ACC011-REVERSAL',
      direction: 'received',
      partyType: 'customer',
      partyId: 'm01-w3-acc011-customer',
      partyName: 'M01 W3 cheque reversal customer',
      bankName: 'Audit Bank',
      dueDate: DateTime.utc(2030, 6, 15),
      amount: 18.75,
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
    );
    final db = SqliteMigrationManager.database!;
    final original = await db.customSelect(
      "SELECT id, direction, amount, status FROM cheques "
      "WHERE cheque_no = 'M01-W3-ACC011-REVERSAL'",
    ).getSingle();
    final chequeId = original.read<String>('id');
    expect(original.read<String>('direction'), 'received');
    expect(original.read<double>('amount'), 18.75);
    expect(original.read<String>('status'), 'pending');

    await AccountingService.bounceCheque(
      chequeId: chequeId,
      reason: 'NSF reversal witness',
      actor: 'M01 W3 audit operator',
    );

    final preserved = await db.customSelect(
      'SELECT cheque_no, direction, amount, status, notes FROM cheques '
      'WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    expect(preserved.read<String>('cheque_no'), 'M01-W3-ACC011-REVERSAL');
    expect(preserved.read<String>('direction'), 'received');
    expect(preserved.read<double>('amount'), 18.75);
    expect(preserved.read<String>('status'), 'bounced');
    expect(preserved.read<String>('notes'), contains('Bounced: NSF reversal witness'));

    final reversalAudit = await db.customSelect(
      'SELECT action, entity_id, details, created_by FROM accounting_audit_log '
      "WHERE action = 'bounce_cheque' AND entity_id = ?",
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).get();
    expect(reversalAudit, hasLength(1));
    expect(reversalAudit.single.read<String>('details'), 'NSF reversal witness');
    expect(reversalAudit.single.read<String>('created_by'), 'M01 W3 audit operator');
  });
}
