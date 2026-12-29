import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  late VentioDriftDatabase db;

  setUp(() async {
    db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
  });

  tearDown(() async {
    await SqliteMigrationManager.resetForTesting();
  });

  test(
    'AUD-T01C-R17-A01-W2-ACC014-REVERSAL close state and original audit survive repeated close',
    () async {
      await AccountingService.createAccountingPeriod(
        name: 'R17-ACC014-REVERSAL',
        startDate: DateTime.utc(2037, 10, 1),
        endDate: DateTime.utc(2037, 10, 31, 23, 59, 59),
        storeId: 'r17-store',
        branchId: 'r17-branch',
      );
      final period = await db.customSelect(
        "SELECT id FROM accounting_periods WHERE name = 'R17-ACC014-REVERSAL'",
      ).getSingle();
      final periodId = period.read<String>('id');

      await AccountingService.closeAccountingPeriod(
        periodId: periodId,
        closedBy: 'r17-close-actor',
      );
      final firstClose = await db.customSelect(
        'SELECT status, closed_at, closed_by FROM accounting_periods WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(periodId)],
      ).getSingle();
      final closedAt = firstClose.read<String>('closed_at');
      expect(firstClose.read<String>('status'), 'closed');
      expect(closedAt, isNotEmpty);
      expect(firstClose.read<String>('closed_by'), 'r17-close-actor');

      // The current API has no reopen or same-period compensation operation.
      // A repeated close is an idempotent no-op and preserves the original
      // closure history; it does not resolve whether reopening is permitted.
      await AccountingService.closeAccountingPeriod(
        periodId: periodId,
        closedBy: 'r17-repeat-actor',
      );

      final afterRepeat = await db.customSelect(
        'SELECT status, closed_at, closed_by FROM accounting_periods WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(periodId)],
      ).getSingle();
      final audits = await db.customSelect(
        """
        SELECT action, details, created_by, store_id, branch_id
        FROM accounting_audit_log
        WHERE entity_type = 'accounting_period' AND entity_id = ?
          AND action = 'close_period'
        """,
        variables: <Variable<Object>>[Variable<String>(periodId)],
      ).get();

      expect(afterRepeat.read<String>('status'), 'closed');
      expect(afterRepeat.read<String>('closed_at'), closedAt);
      expect(afterRepeat.read<String>('closed_by'), 'r17-close-actor');
      expect(audits, hasLength(1));
      expect(audits.single.read<String>('created_by'), 'r17-close-actor');
      expect(audits.single.read<String>('store_id'), 'r17-store');
      expect(audits.single.read<String>('branch_id'), 'r17-branch');
    },
  );
}
