import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
  });

  tearDown(() async {
    await SqliteMigrationManager.resetForTesting();
    await database.close();
  });

  test(
    'AUD-T01C-M01-ACC005-CONCURRENCY concurrent role and legacy updates keep one coherent mapping',
    () async {
      final roleAccount = await AccountingService.createAccount(
        code: 'T01C-ACC005-ROLE',
        name: 'T01C role update account',
        type: 'revenue',
        normalBalance: 'credit',
      );
      final legacyAccount = await AccountingService.createAccount(
        code: 'T01C-ACC005-LEGACY',
        name: 'T01C legacy update account',
        type: 'revenue',
        normalBalance: 'credit',
      );

      final startTogether = Completer<void>();
      Future<void> atSharedStart(Future<void> Function() operation) async {
        await startTogether.future;
        await operation();
      }

      final roleUpdate = atSharedStart(() => AccountingService.updateAccountRole(
            roleKey: 'sales_revenue',
            accountId: roleAccount.id,
          ));
      final legacyUpdate = atSharedStart(() => AccountingService.updateDefaultAccount(
            key: 'default_sales_account_id',
            accountId: legacyAccount.id,
          ));
      startTogether.complete();
      await Future.wait<void>(<Future<void>>[roleUpdate, legacyUpdate]);

      final persisted = await database.customSelect(
        "SELECT key, account_id FROM accounting_settings "
        "WHERE key IN ('role_sales_revenue_account_id', 'default_sales_account_id')",
      ).get();
      final byKey = <String, String>{
        for (final row in persisted)
          row.data['key'].toString(): row.data['account_id'].toString(),
      };
      expect(byKey.keys, containsAll(<String>[
        'role_sales_revenue_account_id',
        'default_sales_account_id',
      ]));
      expect(byKey['role_sales_revenue_account_id'],
          byKey['default_sales_account_id']);
      expect(byKey['role_sales_revenue_account_id'],
          anyOf(roleAccount.id, legacyAccount.id));

      final roleRows = await database.customSelect(
        "SELECT COUNT(*) AS n FROM accounting_settings "
        "WHERE key = 'role_sales_revenue_account_id'",
      ).getSingle();
      final legacyRows = await database.customSelect(
        "SELECT COUNT(*) AS n FROM accounting_settings "
        "WHERE key = 'default_sales_account_id'",
      ).getSingle();
      expect((roleRows.data['n'] as num).toInt(), 1);
      expect((legacyRows.data['n'] as num).toInt(), 1);
    },
  );
}
