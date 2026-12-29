import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/models/expense.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test(
    'AUD-T01C-R17-A01-W2-EXP001-RETRY same create request stays a no-op after edit',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      final db = fixture.database;
      const id = 'r17-exp001-stable-draft';
      const requestId = 'r17-exp001-create-command';
      final original = Expense(
        id: id,
        title: 'Office supplies',
        category: 'Office',
        amount: 31.25,
        date: DateTime.utc(2027, 1, 4),
        notes: 'Original create command',
      );

      Future<int> rowCount(String table) async => (await db.customSelect(
            "SELECT COUNT(*) AS n FROM $table "
            "WHERE entity_type = 'expense' AND entity_id = '$id'",
          ).getSingle())
              .read<int>('n');

      await db.customStatement("""
        CREATE TEMP TRIGGER r17_exp001_retry_fault BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'expense' AND NEW.entity_id = '$id'
        BEGIN SELECT RAISE(ABORT, 'R17 expense create outbox fault'); END
      """);
      await expectLater(
        fixture.store.commerce.addOrUpdateExpense(
          original,
          requestId: requestId,
        ),
        throwsA(predicate((Object error) =>
            error.toString().contains('R17 expense create outbox fault'))),
      );
      expect(await BusinessSqliteStore.readExpenseById(db, id), isNull);
      expect(await rowCount('audit_logs'), 0);
      expect(await rowCount('sync_events'), 0);
      await db.customStatement('DROP TRIGGER r17_exp001_retry_fault');

      await fixture.store.commerce.addOrUpdateExpense(
        original,
        requestId: requestId,
      );
      expect(await BusinessSqliteStore.readExpenseById(db, id), isNotNull);
      expect(await rowCount('audit_logs'), 1);
      expect(await rowCount('sync_events'), 1);

      final interveningEdit = original.copyWith(
        title: 'Revised office supplies',
        notes: 'A later distinct edit',
      );
      await fixture.store.commerce.addOrUpdateExpense(interveningEdit);
      expect(await rowCount('audit_logs'), 2);
      expect(await rowCount('sync_events'), 2);

      await fixture.store.commerce.addOrUpdateExpense(
        original,
        requestId: requestId,
      );
      expect(
        (await BusinessSqliteStore.readExpenseById(db, id))!.title,
        'Revised office supplies',
      );
      expect(await rowCount('audit_logs'), 2);
      expect(await rowCount('sync_events'), 2);

      await expectLater(
        fixture.store.commerce.addOrUpdateExpense(
          original.copyWith(amount: 99),
          requestId: requestId,
        ),
        throwsStateError,
      );
      expect(await rowCount('audit_logs'), 2);
      expect(await rowCount('sync_events'), 2);

      const nextId = 'r17-exp001-new-draft-intent';
      await fixture.store.commerce.addOrUpdateExpense(
        original.copyWith(id: nextId),
        requestId: 'r17-exp001-new-create-command',
      );
      expect(await BusinessSqliteStore.readExpenseById(db, nextId), isNotNull);
      expect(await rowCount('audit_logs'), 2);
      expect(await rowCount('sync_events'), 2);
      final newAuditCount = (await db.customSelect(
        "SELECT COUNT(*) AS n FROM audit_logs "
        "WHERE entity_type = 'expense' AND entity_id = '$nextId'",
      ).getSingle())
          .read<int>('n');
      final newSyncCount = (await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'expense' AND entity_id = '$nextId'",
      ).getSingle())
          .read<int>('n');
      expect(newAuditCount, 1);
      expect(newSyncCount, 1);
    },
  );
}
