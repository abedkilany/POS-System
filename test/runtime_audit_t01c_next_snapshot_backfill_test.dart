import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _source(String path) => readDartLibrarySource(path);

String _method(String source, String prefix) =>
    extractDartMethodSource(source, prefix);

void main() {
  test(
    'AUD-T01C-R18-A05-SNAPSHOT-BACKFILL-01 sales and purchase snapshots publish only after the paired SQL transaction',
    () {
      final migration = _source('lib/data/app_store_startup_migrations.dart');
      final backfill = _method(
        migration,
        'Future<void> _backfillPostedDocumentSnapshotsIfNeeded()',
      );
      final loading = _source('lib/data/app_store_core_loading.dart');

      expect(backfill, contains('await db.transaction(() async {'));
      expect(
        backfill,
        contains("UPDATE sales SET posted_snapshot_json = ? WHERE id = ? AND posted_snapshot_json = ''"),
      );
      expect(
        backfill,
        contains("UPDATE purchases SET posted_snapshot_json = ? WHERE id = ? AND posted_snapshot_json = ''"),
      );
      expect(
        backfill.indexOf('await db.transaction(() async {'),
        lessThan(backfill.indexOf('// Publish cache changes only after the SQL transaction commits.')),
      );
      expect(backfill, contains('for (final entry in backfilledSales.entries)'));
      expect(backfill, contains('for (final entry in backfilledPurchases.entries)'));
      expect(backfill, isNot(contains('UPDATE stock_movements')));
      expect(backfill, isNot(contains('UPDATE journal_entries')));
      expect(backfill, isNot(contains('UPDATE journal_lines')));
      expect(
        loading,
        contains('ensureSalesPageDataLoaded() async'),
      );
      expect(
        loading,
        contains('ensurePurchasesPageDataLoaded() async'),
      );
      expect(loading, contains('ensureHeavyDataLoaded({bool failOnError = false})'));
      expect(loading, contains('._backfillPostedDocumentSnapshotsIfNeeded()'));
    },
  );
}
