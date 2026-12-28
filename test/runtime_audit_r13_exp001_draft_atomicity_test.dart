import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/models/expense.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('EXP-001 draft write, audit and outbox roll back together and same edit is a no-op', () async {
    final fixture = await M03Fixture.open();
    final db = fixture.database;
    const id = 'r13-exp001-draft';
    final draft = Expense(id: id, title: 'R13 draft', category: 'Supplies',
        amount: 12, date: DateTime.utc(2026, 12, 28), notes: '');
    Future<int> count(String table) async => (await db.customSelect(
      "SELECT COUNT(*) AS n FROM $table WHERE entity_type = 'expense' AND entity_id = '$id'",
    ).getSingle()).read<int>('n');
    await db.customStatement("""
      CREATE TEMP TRIGGER r13_exp_fault BEFORE INSERT ON sync_events
      WHEN NEW.entity_type = 'expense' AND NEW.entity_id = '$id'
      BEGIN SELECT RAISE(ABORT, 'r13 expense late outbox fault'); END
    """);
    try {
      await expectLater(fixture.store.commerce.addOrUpdateExpense(draft),
          throwsA(predicate((Object error) => error.toString().contains('r13 expense late outbox fault'))));
      expect(await BusinessSqliteStore.readExpenseById(db, id), isNull);
      expect(fixture.store.commerce.expenses.where((item) => item.id == id), isEmpty);
      expect(await count('audit_logs'), 0);
      expect(await count('sync_events'), 0);
    } finally {
      await db.customStatement('DROP TRIGGER r13_exp_fault');
    }
    await fixture.store.commerce.addOrUpdateExpense(draft);
    final saved = (await BusinessSqliteStore.readExpenseById(db, id))!;
    expect(saved.isDraft, isTrue);
    expect(await count('audit_logs'), 1);
    expect(await count('sync_events'), 1);
    await fixture.store.commerce.addOrUpdateExpense(draft);
    expect((await BusinessSqliteStore.readExpenseById(db, id))!.version, saved.version);
    expect(await count('audit_logs'), 1);
    expect(await count('sync_events'), 1);
    await fixture.store.commerce.addOrUpdateExpense(draft.copyWith(title: 'Distinct edit'));
    expect((await BusinessSqliteStore.readExpenseById(db, id))!.title, 'Distinct edit');
    expect(await count('audit_logs'), 2);
    expect(await count('sync_events'), 2);
  });
}
