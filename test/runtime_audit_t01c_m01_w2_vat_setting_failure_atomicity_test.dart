import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

import 'support/test_business_session_context.dart';

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    AccountingService.setMutationListener(null);
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
  });

  tearDown(() async {
    AccountingService.setMutationListener(null);
    await SqliteMigrationManager.resetForTesting();
    await database.close();
  });

  // AUD-T01C-M01-W2-ACC016-FAILURE_ATOMICITY
  test(
    'failed VAT setting upsert preserves durable and cached value without effects',
    () async {
      final allowed = TestBusinessSessionContext();
      await AccountingService.updateDefaultVatRatePercent(
        8.25,
        authorization: allowed,
      );
      final cachedBefore = await AccountingService.readDefaultVatRatePercent();
      expect(cachedBefore, 8.25);

      final auditBefore = await database.customSelect(
        "SELECT COUNT(*) AS n FROM accounting_audit_log "
        "WHERE action = 'update_setting' "
        "AND entity_id = 'default_vat_rate_percent'",
      ).getSingle();
      var mutationNotifications = 0;
      AccountingService.setMutationListener(() => mutationNotifications++);

      await database.customStatement('''
        CREATE TRIGGER reject_m01_w2_vat_setting_update
        BEFORE UPDATE ON accounting_settings
        WHEN OLD.key = 'default_vat_rate_percent'
          AND NEW.value <> OLD.value
        BEGIN
          SELECT RAISE(ABORT, 'injected M01 W2 VAT setting failure');
        END
      ''');

      await expectLater(
        AccountingService.updateDefaultVatRatePercent(
          31.5,
          authorization: allowed,
        ),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains(
              'injected M01 W2 VAT setting failure',
            ),
          ),
        ),
      );

      final persisted = await database.customSelect(
        "SELECT value FROM accounting_settings "
        "WHERE key = 'default_vat_rate_percent'",
      ).getSingle();
      expect(double.parse(persisted.read<String>('value')), 8.25);
      expect(await AccountingService.readDefaultVatRatePercent(), 8.25);
      expect(mutationNotifications, 0);

      final auditAfter = await database.customSelect(
        "SELECT COUNT(*) AS n FROM accounting_audit_log "
        "WHERE action = 'update_setting' "
        "AND entity_id = 'default_vat_rate_percent'",
      ).getSingle();
      expect(auditAfter.read<int>('n'), auditBefore.read<int>('n'));
    },
  );
}
