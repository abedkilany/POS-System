import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _source(String path) => readDartLibrarySource(path);

String _method(String source, String prefix) =>
    extractDartMethodSource(source, prefix);

void main() {
  test(
    'AUD-T01C-R18-A05-STARTUP-RECOVERY-01 source boundary does not claim verified backup restore',
    () {
      final phase4Source =
          _source('lib/core/services/unified_batch_phase4_closure_service.dart');
      final close = _method(phase4Source, 'Future<void> closeInTransaction()');
      final closeMethod = _method(phase4Source, 'Future<UnifiedBatchPhase4ClosureResult> close(');
      final startup = _source('lib/data/app_store_startup_migrations.dart');
      final costRows = _source(
        'lib/core/storage/sqlite/ventio_drift_database_methods_01.dart',
      );
      final accountSeeds = _source(
        'lib/core/storage/sqlite/ventio_drift_database_methods_07.dart',
      );
      final accountLabels = _source(
        'lib/core/storage/sqlite/ventio_drift_database_methods_08.dart',
      );

      // This is bounded source evidence only. These migrations have no
      // verified pre-change archive or isolated restore entry point, so this
      // witness must remain NOT_RUN for the owner-approved D09 recovery axis.
      expect(closeMethod, contains('await _db.transaction(closeInTransaction)'));
      expect(close, contains('await _assertUnifiedState(normalizedStoreId)'));
      expect(
        close.indexOf('await _assertUnifiedState(normalizedStoreId)'),
        lessThan(close.indexOf('await _lockRuntimeCostingToBatch(')),
      );
      expect(close, isNot(contains('DELETE FROM journal_entries')));
      expect(close, isNot(contains('DELETE FROM journal_lines')));
      expect(startup, contains('await phase4Service.markBlocked(error: error)'));
      expect(
        startup,
        contains("InventoryCostingMethod.batch.code"),
      );
      expect(
        startup.indexOf('await phase4Service.close('),
        lessThan(startup.indexOf('InventoryCostingMethod.batch.code')),
      );

      final normalize = _method(costRows, 'Future<void> _normalizeProductCostRows()');
      expect(normalize, contains('await transaction(() async {'));
      expect(normalize, contains('ROW_NUMBER() OVER'));
      expect(normalize, contains('CREATE UNIQUE INDEX IF NOT EXISTS'));
      expect(normalize, isNot(contains('DELETE FROM products')));
      expect(normalize, isNot(contains('DELETE FROM journal_entries')));
      expect(normalize, isNot(contains('DELETE FROM journal_lines')));

      expect(accountSeeds, contains('INSERT OR IGNORE INTO accounts'));
      expect(accountLabels, contains('WHERE id = ? AND is_system = 1'));
      expect(accountSeeds, isNot(contains('DELETE FROM accounts')));
      expect(accountLabels, isNot(contains('DELETE FROM accounts')));
      expect(accountLabels, isNot(contains('UPDATE journal_entries')));
      expect(accountLabels, isNot(contains('UPDATE journal_lines')));
      expect(phase4Source, isNot(contains('restorePreCutoverBackup')));
      expect(costRows, isNot(contains('product_costs_normalization_archive')));
      expect(accountLabels, isNot(contains('accounting_labels_migration_archive')));
    },
  );
}
