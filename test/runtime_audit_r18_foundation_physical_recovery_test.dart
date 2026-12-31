import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:ventio/core/storage/sqlite/physical_recovery_archive.dart';
import 'package:ventio/core/storage/sqlite/sqlite_database_connection_io.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

List<Map<String, Object?>> rows(Database db, String sql) =>
    db.select(sql).map((row) => Map<String, Object?>.from(row)).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AUX-073 and AUX-074 native foundation checkpoint recovers exact preimage in isolation', () async {
    final root = await Directory.systemTemp.createTemp('r18-foundation-recovery-');
    final file = File(p.join(root.path, 'ventio.sqlite'));
    try {
      final initial = VentioDriftDatabase(NativeDatabase(file));
      try {
        await initial.initializeFoundation();
      } finally {
        await initial.close();
      }

      final before = sqlite3.open(file.path);
      late List<Map<String, Object?>> costs, accounts, sessions, history, journalLines;
      try {
        before.execute('PRAGMA journal_mode=WAL');
        before.execute('DROP INDEX idx_product_costs_product_active');
        for (final entry in [('old-row', '2026-01-01', 2), ('new-row', '2026-02-01', 5)]) {
          before.execute(
              "INSERT INTO product_costs (id,entity_type,created_at,updated_at,product_id,average_cost,last_cost,currency_code) "
              "VALUES (?,'productCost',?,?,'product-fixture',?,?,'USD')",
              [entry.$1, entry.$2, entry.$2, entry.$3, entry.$3]);
        }
        before.execute("UPDATE accounts SET name='Original cash', description='Original description' WHERE id='acc_cash'");
        before.execute("UPDATE accounts SET is_postable=1 WHERE id='acc_assets'");
        before.execute("UPDATE payment_accounts SET name='Original payment' WHERE id='pa_cash'");
        before.execute("UPDATE cost_centers SET name='Original cost center' WHERE id='cc_main'");
        before.execute("UPDATE accounting_branches SET name='Original branch' WHERE id='br_main'");
        before.execute("UPDATE accounting_settings SET value='12' WHERE key='accounting_engine_version'");
        before.execute("UPDATE cash_locations SET account_id='acc_cash' WHERE id='cl_main_drawer'");
        before.execute("INSERT INTO cash_drawer_sessions (id,drawer_no,opened_at,cash_location_id) VALUES ('drawer-old','D-1','2026-01-01','')");
        before.execute("INSERT INTO journal_entries (id,entry_no,entry_date,description,created_at,updated_at) "
            "VALUES ('posted-original','J-1','2026-01-01','Original journal','2026-01-01','2026-01-01')");
        before.execute("INSERT INTO journal_lines (id,entry_id,line_no,account_id,debit,credit,created_at,updated_at) "
            "VALUES ('debit-old','posted-original',1,'acc_cash',10,0,'2026-01-01','2026-01-01'),"
            "('credit-old','posted-original',2,'acc_sales',0,10,'2026-01-01','2026-01-01')");
        journalLines = rows(before, 'SELECT * FROM journal_lines ORDER BY id');
        costs = rows(before, 'SELECT * FROM product_costs ORDER BY id');
        accounts = rows(before, 'SELECT * FROM accounts ORDER BY id');
        sessions = rows(before, 'SELECT * FROM cash_drawer_sessions ORDER BY id');
        history = rows(before, 'SELECT * FROM journal_entries ORDER BY id');

        // Same native file-opening boundary as the production LazyDatabase.
        // Keep the original connection open to exercise committed WAL pages.
        final reopened = VentioDriftDatabase(await openVentioNativeDatabase(file));
        try {
          await reopened.initializeFoundation();
        } finally {
          await reopened.close();
        }
        expect(rows(before, 'SELECT id FROM product_costs ORDER BY id'), [{'id': 'new-row'}]);
        expect(rows(before, "SELECT name FROM accounts WHERE id='acc_cash'"),
            isNot([{'name': 'Original cash'}]));
        expect(rows(before, "SELECT cash_location_id FROM cash_drawer_sessions WHERE id='drawer-old'"),
            [{'cash_location_id': 'cl_main_drawer'}]);

        final vault = Directory(p.join(root.path, 'migration-recovery'));
        final checkpoint = (await vault.list().where((item) => item is Directory).toList()).single as Directory;
        final receipt = await PhysicalRecoveryArchive.verify(checkpoint);
        expect(receipt['operation'], 'foundation-before-initialization');
        expect(rows(before, "SELECT value FROM migration_meta WHERE key='foundation_recovery_checkpoint_v1'"),
            [{'value': receipt['captureId']}]);
        // Reopening with the same semantic foundation must not create a
        // second full database archive.
        final unchanged = VentioDriftDatabase(await openVentioNativeDatabase(file));
        try {
          await unchanged.initializeFoundation();
        } finally {
          await unchanged.close();
        }
        expect(await vault.list().where((item) => item is Directory).length, 1);
        final copy = await PhysicalRecoveryArchive.restoreForInspection(
            checkpoint: checkpoint, outputRoot: Directory(p.join(root.path, 'recovered')));
        final isolated = sqlite3.open(copy.path, mode: OpenMode.readOnly);
        try {
          expect(rows(isolated, 'SELECT * FROM product_costs ORDER BY id'), costs);
          expect(rows(isolated, 'SELECT * FROM accounts ORDER BY id'), accounts);
          expect(rows(isolated, 'SELECT * FROM cash_drawer_sessions ORDER BY id'), sessions);
          expect(rows(isolated, 'SELECT * FROM journal_entries ORDER BY id'), history);
          expect(rows(isolated, 'SELECT * FROM journal_lines ORDER BY id'), journalLines);
          expect(rows(isolated, "SELECT name FROM payment_accounts WHERE id='pa_cash'"), [{'name':'Original payment'}]);
          expect(rows(isolated, "SELECT name FROM cost_centers WHERE id='cc_main'"), [{'name':'Original cost center'}]);
          expect(rows(isolated, "SELECT name FROM accounting_branches WHERE id='br_main'"), [{'name':'Original branch'}]);
          expect(rows(isolated, "SELECT value FROM accounting_settings WHERE key='accounting_engine_version'"), [{'value':'12'}]);
          expect(rows(isolated, "SELECT account_id FROM cash_locations WHERE id='cl_main_drawer'"), [{'account_id':'acc_cash'}]);
        } finally {
          isolated.dispose();
        }
        expect(rows(before, 'SELECT * FROM journal_entries ORDER BY id'), history);
        expect(rows(before, 'SELECT * FROM journal_lines ORDER BY id'), journalLines);
        expect(rows(before, 'SELECT id FROM product_costs ORDER BY id'), [{'id':'new-row'}]);
        // The archived preimage cannot be used if its bytes change.
        final image = File(p.join(checkpoint.path, PhysicalRecoveryArchive.databaseName));
        await image.writeAsBytes([1], mode: FileMode.append, flush: true);
        await expectLater(PhysicalRecoveryArchive.restoreForInspection(
            checkpoint: checkpoint, outputRoot: Directory(p.join(root.path, 'bad-restore'))), throwsStateError);
        expect(rows(before, 'SELECT id FROM product_costs ORDER BY id'), [{'id':'new-row'}]);
      } finally {
        before.dispose();
      }
    } finally {
      await root.delete(recursive: true);
    }
  });
}
