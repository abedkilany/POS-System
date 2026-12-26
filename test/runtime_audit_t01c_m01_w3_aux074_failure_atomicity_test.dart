import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<int> _rowCount(VentioDriftDatabase database, String table) async {
  final row = await database.customSelect(
    'SELECT COUNT(*) AS row_count FROM $table',
  ).getSingle();
  return (row.data['row_count'] as num).toInt();
}

void main() {
  test(
    'foundation seeding recovers after a later default account insert aborts',
    () async {
      final database = VentioDriftDatabase(NativeDatabase.memory());
      try {
        // Match the account schema so the failure is injected after foundation
        // DDL has begun and after the first default account can be persisted.
        await database.customStatement('''
          CREATE TABLE accounts (
            id TEXT PRIMARY KEY NOT NULL,
            code TEXT NOT NULL,
            name TEXT NOT NULL,
            type TEXT NOT NULL,
            subtype TEXT NOT NULL DEFAULT '',
            parent_id TEXT NOT NULL DEFAULT '',
            normal_balance TEXT NOT NULL,
            currency TEXT NOT NULL DEFAULT 'USD',
            is_system INTEGER NOT NULL DEFAULT 0,
            is_postable INTEGER NOT NULL DEFAULT 1,
            is_active INTEGER NOT NULL DEFAULT 1,
            description TEXT NOT NULL DEFAULT '',
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            deleted_at TEXT NOT NULL DEFAULT '',
            device_id TEXT NOT NULL DEFAULT '',
            sync_status TEXT NOT NULL DEFAULT '',
            store_id TEXT NOT NULL DEFAULT '',
            branch_id TEXT NOT NULL DEFAULT '',
            version INTEGER NOT NULL DEFAULT 1
          )
        ''');
        await database.customStatement('''
          CREATE TRIGGER w3_abort_after_first_default_account
          BEFORE INSERT ON accounts
          WHEN NEW.id = 'acc_cash'
          BEGIN
            SELECT RAISE(ABORT, 'injected failure after acc_assets');
          END
        ''');

        await expectLater(database.initializeFoundation(), throwsA(anything));

        final partialAccounts = await database.customSelect(
          'SELECT id FROM accounts ORDER BY id',
        ).get();
        expect(
          partialAccounts.map((row) => row.data['id']).toList(),
          <Object?>['acc_assets'],
          reason: 'The injected failure occurs after one durable seed row.',
        );
        expect(await _rowCount(database, 'accounting_settings'), 0);
        expect(await _rowCount(database, 'payment_accounts'), 0);

        await database.customStatement(
          'DROP TRIGGER w3_abort_after_first_default_account',
        );
        await database.initializeFoundation();

        final recoveredAccounts = await database.customSelect(
          "SELECT id FROM accounts WHERE id IN ('acc_assets', 'acc_cash') ORDER BY id",
        ).get();
        expect(
          recoveredAccounts.map((row) => row.data['id']).toList(),
          <Object?>['acc_assets', 'acc_cash'],
        );
        expect(
          await database.customSelect(
            "SELECT account_id FROM accounting_settings WHERE key = 'default_cash_account_id'",
          ).getSingle().then((row) => row.data['account_id']),
          'acc_cash',
        );
        expect(
          await database.customSelect(
            "SELECT account_id FROM accounting_settings WHERE key = 'role_cash_account_id'",
          ).getSingle().then((row) => row.data['account_id']),
          'acc_cash',
        );

        final recoveredPaymentAccounts = await database.customSelect(
          'SELECT id, type, account_id FROM payment_accounts ORDER BY id',
        ).get();
        expect(
          recoveredPaymentAccounts.map((row) => row.data).toList(),
          <Map<String, Object?>>[
            <String, Object?>{
              'id': 'pa_bank',
              'type': 'bank',
              'account_id': 'acc_bank',
            },
            <String, Object?>{
              'id': 'pa_cash',
              'type': 'cash',
              'account_id': 'acc_cash',
            },
          ],
        );

        final recoveredCounts = <String, int>{
          'accounts': await _rowCount(database, 'accounts'),
          'accounting_settings': await _rowCount(database, 'accounting_settings'),
          'payment_accounts': await _rowCount(database, 'payment_accounts'),
        };
        await database.initializeFoundation();
        expect(
          <String, int>{
            'accounts': await _rowCount(database, 'accounts'),
            'accounting_settings': await _rowCount(database, 'accounting_settings'),
            'payment_accounts': await _rowCount(database, 'payment_accounts'),
          },
          recoveredCounts,
          reason: 'Re-running seed recovery must not duplicate rows.',
        );
      } finally {
        await database.close();
      }
    },
  );
}
