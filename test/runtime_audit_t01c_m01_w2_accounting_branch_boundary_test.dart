import 'package:drift/drift.dart' hide isNotNull;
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
    'AUD-T01C-M01-W2-ACC022-INVALID branch table identifier rejects before branch writes',
    () async {
      final branchRowsBefore = await database.customSelect(
        'SELECT * FROM accounting_branches ORDER BY id',
      ).get();
      final branchAuditBefore = await database.customSelect(
        "SELECT * FROM accounting_audit_log WHERE entity_type = 'accounting_branches' ORDER BY id",
      ).get();

      await expectLater(
        AccountingService.createSimpleMasterData(
          table: 'accounting_branches_shadow',
          code: "BR'); DELETE FROM accounting_branches; --",
          name: "Main branch'); DELETE FROM accounting_branches; --",
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            'جدول بيانات محاسبية أساسية غير مدعوم: '
                'accounting_branches_shadow',
          ),
        ),
      );

      final branchRowsAfter = await database.customSelect(
        'SELECT * FROM accounting_branches ORDER BY id',
      ).get();
      final branchAuditAfter = await database.customSelect(
        "SELECT * FROM accounting_audit_log WHERE entity_type = 'accounting_branches' ORDER BY id",
      ).get();
      expect(
        branchRowsAfter.map((row) => row.data),
        branchRowsBefore.map((row) => row.data),
      );
      expect(
        branchAuditAfter.map((row) => row.data),
        branchAuditBefore.map((row) => row.data),
      );
      final branchTableStillExists = await database.customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'accounting_branches'",
      ).get();
      expect(branchTableStillExists, hasLength(1));
    },
  );
}
