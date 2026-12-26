import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/accounting/accounting_account_role.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<int> _rowCount(VentioDriftDatabase database, String table) async {
  final row = await database.customSelect(
    'SELECT COUNT(*) AS row_count FROM $table',
  ).getSingle();
  return (row.data['row_count'] as num).toInt();
}

Future<List<Map<String, Object?>>> _rows(
  VentioDriftDatabase database,
  String sql,
) async {
  final rows = await database.customSelect(sql).get();
  return rows.map((row) => Map<String, Object?>.from(row.data)).toList();
}

Future<Map<String, List<Map<String, Object?>>>> _seedSnapshot(
  VentioDriftDatabase database,
) async => <String, List<Map<String, Object?>>>{
      'accounts': await _rows(
        database,
        '''
          SELECT id, code, name, type, subtype, parent_id, normal_balance,
                 currency, is_system, is_postable, is_active, description,
                 deleted_at, device_id, sync_status, store_id, branch_id, version
          FROM accounts ORDER BY id
        ''',
      ),
      'payment_accounts': await _rows(
        database,
        '''
          SELECT id, name, type, account_id, is_default, is_active, notes,
                 deleted_at, store_id, branch_id
          FROM payment_accounts ORDER BY id
        ''',
      ),
      'accounting_settings': await _rows(
        database,
        '''
          SELECT key, account_id, value, description
          FROM accounting_settings ORDER BY key
        ''',
      ),
      'cost_centers': await _rows(
        database,
        '''
          SELECT id, code, name, is_active, notes
          FROM cost_centers ORDER BY id
        ''',
      ),
      'accounting_branches': await _rows(
        database,
        '''
          SELECT id, code, name, is_active, notes
          FROM accounting_branches ORDER BY id
        ''',
      ),
    };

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

        final expectedRoles = <String, String>{
          for (final role in AccountingAccountRole.all)
            role.settingKey: role.defaultAccountId,
        };
        final roleRows = await _rows(
          database,
          '''
            SELECT s.key, s.account_id, a.id AS account_exists,
                   a.is_active, a.is_postable
            FROM accounting_settings s
            LEFT JOIN accounts a ON a.id = s.account_id
            WHERE s.key LIKE 'role_%_account_id'
            ORDER BY s.key
          ''',
        );
        expect(roleRows, hasLength(expectedRoles.length));
        expect(
          <String, String>{
            for (final row in roleRows)
              row['key']! as String: row['account_id']! as String,
          },
          expectedRoles,
        );
        expect(
          roleRows.every(
            (row) =>
                row['account_exists'] == row['account_id'] &&
                row['is_active'] == 1 &&
                row['is_postable'] == 1,
          ),
          isTrue,
          reason: 'Every seeded role must reference an active postable account.',
        );

        final expectedLegacySettings = <String, String>{
          'default_cash_account_id': 'acc_cash',
          'default_bank_account_id': 'acc_bank',
          'default_customers_account_id': 'acc_customers',
          'default_suppliers_account_id': 'acc_suppliers',
          'default_inventory_account_id': 'acc_inventory',
          'default_fixed_assets_account_id': 'acc_fixed_assets',
          'default_accumulated_depreciation_account_id': 'acc_accum_depreciation',
          'default_depreciation_expense_account_id': 'acc_depreciation_expense',
          'default_sales_account_id': 'acc_sales',
          'default_cogs_account_id': 'acc_cogs',
          'default_expense_account_id': 'acc_general_expenses',
          'default_equity_account_id': 'acc_owner_capital',
          'default_cash_over_short_account_id': 'acc_cash_over_short',
          'default_sales_tax_account_id': 'acc_vat_output',
          'default_purchase_tax_account_id': 'acc_vat_input',
          'default_tax_payable_account_id': 'acc_vat_output',
        };
        final legacyRows = await _rows(
          database,
          '''
            SELECT key, account_id FROM accounting_settings
            WHERE key LIKE 'default_%_account_id' ORDER BY key
          ''',
        );
        expect(
          <String, String>{
            for (final row in legacyRows)
              row['key']! as String: row['account_id']! as String,
          },
          expectedLegacySettings,
        );
        expect(
          await database.customSelect(
            "SELECT value FROM accounting_settings WHERE key = 'accounting_engine_version'",
          ).getSingle().then((row) => row.data['value']),
          '13',
        );
        expect(
          await database.customSelect(
            "SELECT value FROM accounting_settings WHERE key = 'default_vat_rate_percent'",
          ).getSingle().then((row) => row.data['value']),
          '0',
        );
        final expectedSettingKeys = <String>{
          ...expectedLegacySettings.keys,
          'default_vat_rate_percent',
          'accounting_engine_version',
          ...expectedRoles.keys,
        };
        final actualSettingKeys = await _rows(
          database,
          'SELECT key FROM accounting_settings ORDER BY key',
        );
        expect(
          actualSettingKeys.map((row) => row['key'] as String).toSet(),
          expectedSettingKeys,
          reason: 'Only the complete foundation settings and role set is seeded.',
        );

        final recoveredPaymentAccounts = await database.customSelect(
          '''
            SELECT id, name, type, account_id, is_default, is_active, notes,
                   deleted_at, store_id, branch_id
            FROM payment_accounts ORDER BY id
          ''',
        ).get();
        expect(
          recoveredPaymentAccounts.map((row) => row.data).toList(),
          <Map<String, Object?>>[
            <String, Object?>{
              'id': 'pa_bank',
              'name': 'البنك / البطاقة',
              'type': 'bank',
              'account_id': 'acc_bank',
              'is_default': 1,
              'is_active': 1,
              'notes': 'حساب دفع افتراضي للمحاسبة المتقدمة',
              'deleted_at': '',
              'store_id': '',
              'branch_id': '',
            },
            <String, Object?>{
              'id': 'pa_cash',
              'name': 'درج النقد',
              'type': 'cash',
              'account_id': 'acc_cash',
              'is_default': 1,
              'is_active': 1,
              'notes': 'حساب دفع افتراضي للمحاسبة المتقدمة',
              'deleted_at': '',
              'store_id': '',
              'branch_id': '',
            },
          ],
        );

        expect(
          await database.customSelect(
            "SELECT id, code, name, is_active, notes FROM cost_centers WHERE id = 'cc_main'",
          ).getSingle().then((row) => row.data),
          <String, Object?>{
            'id': 'cc_main',
            'code': 'MAIN',
            'name': 'مركز التكلفة الرئيسي',
            'is_active': 1,
            'notes': 'مركز التكلفة الافتراضي',
          },
        );
        expect(
          await database.customSelect(
            "SELECT id, code, name, is_active, notes FROM accounting_branches WHERE id = 'br_main'",
          ).getSingle().then((row) => row.data),
          <String, Object?>{
            'id': 'br_main',
            'code': 'MAIN',
            'name': 'الفرع الرئيسي',
            'is_active': 1,
            'notes': 'الفرع المحاسبي الافتراضي',
          },
        );

        final recoveredSnapshot = await _seedSnapshot(database);
        expect(recoveredSnapshot['accounts'], isNotEmpty);
        expect(
          recoveredSnapshot['accounts']!.map((row) => row['id']),
          containsAll(<String>[
            'acc_assets',
            'acc_cash',
            for (final role in AccountingAccountRole.all) role.defaultAccountId,
          ]),
        );
        expect(recoveredSnapshot['payment_accounts'], hasLength(2));
        expect(recoveredSnapshot['cost_centers'], hasLength(1));
        expect(recoveredSnapshot['accounting_branches'], hasLength(1));

        await database.initializeFoundation();
        expect(await _seedSnapshot(database), recoveredSnapshot,
            reason:
                'A second initialization preserves all recovered seeded defaults.');
      } finally {
        await database.close();
      }
    },
  );
}
