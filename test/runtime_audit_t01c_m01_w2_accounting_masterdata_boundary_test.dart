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
    'AUD-T01C-M01-W2-ACC021-INVALID unsupported master-data table and quoted payload stay bounded',
    () async {
      final costCentersBefore = await database.customSelect(
        'SELECT * FROM cost_centers ORDER BY id',
      ).get();
      final branchesBefore = await database.customSelect(
        'SELECT * FROM accounting_branches ORDER BY id',
      ).get();
      final auditBefore = await database.customSelect(
        'SELECT * FROM accounting_audit_log ORDER BY id',
      ).get();

      await expectLater(
        AccountingService.createSimpleMasterData(
          table: 'cost_centers; DELETE FROM accounting_branches; --',
          code: "CC'); DELETE FROM cost_centers; --",
          name: "O'Brien'); DELETE FROM accounting_branches; --",
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            'جدول بيانات محاسبية أساسية غير مدعوم: '
                'cost_centers; DELETE FROM accounting_branches; --',
          ),
        ),
      );
      final costCentersAfterRejected = await database.customSelect(
        'SELECT * FROM cost_centers ORDER BY id',
      ).get();
      final branchesAfterRejected = await database.customSelect(
        'SELECT * FROM accounting_branches ORDER BY id',
      ).get();
      final auditAfterRejected = await database.customSelect(
        'SELECT * FROM accounting_audit_log ORDER BY id',
      ).get();
      expect(
        costCentersAfterRejected.map((row) => row.data),
        costCentersBefore.map((row) => row.data),
      );
      expect(
        branchesAfterRejected.map((row) => row.data),
        branchesBefore.map((row) => row.data),
      );
      expect(
        auditAfterRejected.map((row) => row.data),
        auditBefore.map((row) => row.data),
      );

      const quotedCode = "CC' ); DROP TABLE accounting_branches; --";
      const quotedName = "Owner's cost center; --";
      await AccountingService.createSimpleMasterData(
        table: 'cost_centers',
        code: '  $quotedCode  ',
        name: '  $quotedName  ',
      );
      final literalRow = await database.customSelect(
        'SELECT code, name, is_active FROM cost_centers WHERE code = ?',
        variables: const <Variable<Object>>[Variable<String>(
          "CC' ); DROP TABLE ACCOUNTING_BRANCHES; --",
        )],
      ).getSingle();
      expect(
        literalRow.read<String>('code'),
        "CC' ); DROP TABLE ACCOUNTING_BRANCHES; --",
      );
      expect(literalRow.read<String>('name'), quotedName);
      expect(literalRow.read<int>('is_active'), 1);
      final branchesStillPresent = await database.customSelect(
        'SELECT * FROM accounting_branches ORDER BY id',
      ).get();
      expect(
        branchesStillPresent.map((row) => row.data),
        branchesBefore.map((row) => row.data),
      );
    },
  );
}
