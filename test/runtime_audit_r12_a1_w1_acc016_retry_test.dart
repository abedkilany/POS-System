import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/test_business_session_context.dart';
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
    await db.close();
    await SqliteMigrationManager.resetForTesting();
  });

  test('replaying the same default VAT rate does not rewrite or re-audit it',
      () async {
    final authorization = TestBusinessSessionContext();
    await AccountingService.updateDefaultVatRatePercent(
      21.5,
      authorization: authorization,
    );
    final first = await db.customSelect(
      "SELECT value, updated_at FROM accounting_settings WHERE key = 'default_vat_rate_percent'",
    ).getSingle();
    final firstAuditCount = await db.customSelect(
      "SELECT COUNT(*) AS count FROM accounting_audit_log WHERE entity_type = 'accounting_setting' AND entity_id = 'default_vat_rate_percent' AND action = 'update_setting'",
    ).getSingle();

    await AccountingService.updateDefaultVatRatePercent(
      21.5,
      authorization: authorization,
    );

    final replay = await db.customSelect(
      "SELECT value, updated_at FROM accounting_settings WHERE key = 'default_vat_rate_percent'",
    ).getSingle();
    final replayAuditCount = await db.customSelect(
      "SELECT COUNT(*) AS count FROM accounting_audit_log WHERE entity_type = 'accounting_setting' AND entity_id = 'default_vat_rate_percent' AND action = 'update_setting'",
    ).getSingle();

    expect(replay.read<String>('value'), first.read<String>('value'));
    expect(replay.read<String>('updated_at'), first.read<String>('updated_at'));
    expect(firstAuditCount.read<int>('count'), 1);
    expect(replayAuditCount.read<int>('count'), 1);
  });
}
