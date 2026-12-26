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
    'AUD-T01C-M01-W1-AUX074-PHYSICAL_READS foundation initialization persists exact account and role rows',
    () async {
      const accountsSql = '''
        SELECT id, code, name, type, is_postable
        FROM accounts
        WHERE is_system = 1 AND deleted_at = ''
        ORDER BY id
      ''';
      const rolesSql = '''
        SELECT key, account_id
        FROM accounting_settings
        WHERE key LIKE 'role_%_account_id'
           OR key LIKE 'default_%_account_id'
        ORDER BY key
      ''';

      final accountsBefore = await _rows(database, accountsSql);
      final rolesBefore = await _rows(database, rolesSql);
      expect(accountsBefore, isNotEmpty);
      expect(rolesBefore, isNotEmpty);
      expect(
        accountsBefore.any((row) => row['id'] == 'acc_cash'),
        isTrue,
        reason: 'The foundation seed must persist its canonical cash account.',
      );
      expect(
        rolesBefore.any((row) => row['key'] == 'role_sales_revenue_account_id'),
        isTrue,
      );

      await database.initializeFoundation();

      final accountsAfter = await _rows(database, accountsSql);
      final rolesAfter = await _rows(database, rolesSql);
      expect(accountsAfter, accountsBefore);
      expect(rolesAfter, rolesBefore);
    },
  );
}
