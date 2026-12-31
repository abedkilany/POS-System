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
    'AUD-T01C-M01-W2-ACC022-INVALID branch identifier rejects and quoted payload stays literal',
    () async {
      final costCentersBefore = await database.customSelect(
        'SELECT * FROM cost_centers ORDER BY id',
      ).get();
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

      const quotedCode = "BR' ); DROP TABLE accounting_branches; --";
      const quotedName = "Owner's branch; --";
      await AccountingService.createSimpleMasterData(
        table: 'accounting_branches',
        code: '  $quotedCode  ',
        name: '  $quotedName  ',
      );
      final literalBranch = await database.customSelect(
        'SELECT code, name, is_active FROM accounting_branches WHERE code = ?',
        variables: const <Variable<Object>>[
          Variable<String>("BR' ); DROP TABLE ACCOUNTING_BRANCHES; --"),
        ],
      ).getSingle();
      expect(
        literalBranch.read<String>('code'),
        "BR' ); DROP TABLE ACCOUNTING_BRANCHES; --",
      );
      expect(literalBranch.read<String>('name'), quotedName);
      expect(literalBranch.read<int>('is_active'), 1);
      final costCentersAfter = await database.customSelect(
        'SELECT * FROM cost_centers ORDER BY id',
      ).get();
      expect(
        costCentersAfter.map((row) => row.data),
        costCentersBefore.map((row) => row.data),
      );
    },
  );
}
