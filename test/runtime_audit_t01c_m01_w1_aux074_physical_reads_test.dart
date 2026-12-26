import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<List<Map<String, Object?>>> _rows(
  VentioDriftDatabase database,
  String sql,
) async {
  final result = await database.customSelect(sql).get();
  return result.map((row) => Map<String, Object?>.from(row.data)).toList();
}

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
  });

  tearDown(() async {
    await database.close();
  });

  test(
    'AUD-T01C-M01-W1-AUX074-PHYSICAL_READS initialization persists the full accounting foundation and Arabic defaults',
    () async {
      const queries = <String, String>{
        'chart': '''
          SELECT id, code, name, type, subtype, parent_id, normal_balance,
                 is_postable, is_system, description
          FROM accounts
          WHERE is_system = 1 AND deleted_at = ''
          ORDER BY id
        ''',
        'settings': '''
          SELECT key, account_id, value, description
          FROM accounting_settings
          WHERE key LIKE 'role_%_account_id'
             OR key LIKE 'default_%_account_id'
             OR key IN ('accounting_engine_version', 'default_vat_rate_percent')
          ORDER BY key
        ''',
        'payment_accounts': '''
          SELECT id, name, type, account_id, is_default, is_active, notes
          FROM payment_accounts
          WHERE id IN ('pa_cash', 'pa_bank') AND deleted_at = ''
          ORDER BY id
        ''',
        'cash_locations': '''
          SELECT id, code, name, type, account_id, parent_id,
                 payment_account_id, is_default, is_active, allow_negative,
                 current_balance, notes
          FROM cash_locations
          WHERE id IN ('cl_main_vault', 'cl_main_drawer', 'cl_main_bank')
            AND deleted_at = ''
          ORDER BY id
        ''',
        'cost_centers': '''
          SELECT id, code, name, is_active, notes
          FROM cost_centers WHERE id = 'cc_main' AND deleted_at = ''
        ''',
        'accounting_branches': '''
          SELECT id, code, name, is_active, notes
          FROM accounting_branches WHERE id = 'br_main' AND deleted_at = ''
        ''',
      };

      Future<Map<String, List<Map<String, Object?>>>> readFoundation() async =>
          <String, List<Map<String, Object?>>>{
            for (final query in queries.entries)
              query.key: await _rows(database, query.value),
          };

      final before = await readFoundation();
      expect(before['chart'], isNotEmpty);
      expect(before['settings'], isNotEmpty);
      expect(before['payment_accounts'], hasLength(2));
      expect(before['cash_locations'], hasLength(3));
      expect(before['cost_centers'], hasLength(1));
      expect(before['accounting_branches'], hasLength(1));

      final chartNames = <String, String>{
        for (final row in before['chart']!)
          row['id']!.toString(): row['name']!.toString(),
      };
      const migratedAccountNames = <String, String>{
        'acc_assets': 'الأصول',
        'acc_cash': 'النقدية',
        'acc_bank': 'البنك',
        'acc_customers': 'العملاء / الذمم المدينة',
        'acc_inventory': 'المخزون',
        'acc_fixed_assets': 'الأصول الثابتة',
        'acc_accum_depreciation': 'مجمع الإهلاك',
        'acc_vat_input': 'ضريبة المدخلات / ضريبة قابلة للاسترداد',
        'acc_liabilities': 'الالتزامات',
        'acc_suppliers': 'الموردون / الذمم الدائنة',
        'acc_vat_output': 'ضريبة المخرجات / ضريبة مستحقة',
        'acc_equity': 'حقوق الملكية',
        'acc_owner_capital': 'رأس مال المالك',
        'acc_revenue': 'الإيرادات',
        'acc_sales': 'إيرادات المبيعات',
        'acc_cost_of_sales': 'تكلفة المبيعات',
        'acc_cogs': 'تكلفة البضاعة المباعة',
        'acc_expenses': 'المصروفات',
        'acc_general_expenses': 'مصروفات عامة',
        'acc_cash_over_short': 'زيادة / عجز النقدية',
        'acc_depreciation_expense': 'مصروف الإهلاك',
      };
      for (final expected in migratedAccountNames.entries) {
        expect(chartNames[expected.key], expected.value,
            reason: 'Arabic account label must be persisted for ${expected.key}.');
      }
      expect(
        before['settings']!.any(
          (row) =>
              row['key'] == 'role_sales_revenue_account_id' &&
              row['account_id'] == 'acc_sales',
        ),
        isTrue,
      );
      expect(
        before['settings']!.any(
          (row) =>
              row['key'] == 'accounting_engine_version' && row['value'] == '13',
        ),
        isTrue,
      );
      expect(
        before['payment_accounts']!.any(
          (row) =>
              row['id'] == 'pa_cash' &&
              row['name'] == 'درج النقد' &&
              row['type'] == 'cash' &&
              row['account_id'] == 'acc_cash' &&
              row['is_default'] == 1 &&
              row['notes'] == 'حساب دفع افتراضي للمحاسبة المتقدمة',
        ),
        isTrue,
      );
      expect(
        before['payment_accounts']!.any(
          (row) =>
              row['id'] == 'pa_bank' &&
              row['name'] == 'البنك / البطاقة' &&
              row['type'] == 'bank' &&
              row['account_id'] == 'acc_bank' &&
              row['is_default'] == 1,
        ),
        isTrue,
      );
      expect(
        before['cash_locations']!.any(
          (row) =>
              row['id'] == 'cl_main_vault' &&
              row['name'] == 'الخزنة الرئيسية' &&
              row['account_id'] == 'acc_main_vault' &&
              row['payment_account_id'] == 'pa_cash' &&
              row['is_default'] == 1,
        ),
        isTrue,
      );
      expect(
        before['cash_locations']!.any(
          (row) =>
              row['id'] == 'cl_main_drawer' &&
              row['name'] == 'درج النقد الرئيسي' &&
              row['account_id'] == 'acc_main_drawer' &&
              row['parent_id'] == 'cl_main_vault' &&
              row['payment_account_id'] == 'pa_cash' &&
              row['is_default'] == 1,
        ),
        isTrue,
      );
      expect(
        before['cash_locations']!.any(
          (row) =>
              row['id'] == 'cl_main_bank' &&
              row['name'] == 'البنك الرئيسي' &&
              row['account_id'] == 'acc_main_bank' &&
              row['payment_account_id'] == 'pa_bank' &&
              row['is_default'] == 1,
        ),
        isTrue,
      );
      expect(
        before['cost_centers']!.single,
        containsPair('name', 'مركز التكلفة الرئيسي'),
      );
      expect(
        before['accounting_branches']!.single,
        containsPair('name', 'الفرع الرئيسي'),
      );

      await database.initializeFoundation();

      final after = await readFoundation();
      expect(after, before,
          reason:
              'Reinitialization must preserve every persisted accounting foundation row and migrated Arabic value.');
    },
  );
}
