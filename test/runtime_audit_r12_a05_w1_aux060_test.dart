import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test('R12 AUX-060 skips accounting sync capture without an open SQLite store',
      () {
    final appSource = _library('lib/app_split_01.dart');
    final init = _method(appSource, 'void initState()');
    final dispose = _method(appSource, 'void dispose()');
    final syncSource = _library('lib/data/app_store_persistence_sync_core_outbox.dart');
    final capture = _method(
      syncSource,
      'Future<void> recordPhase8AccountingMutationForSync()',
    );

    expect(init, contains('AccountingService.setMutationListener(()'));
    expect(init, contains('_store.notifyListeners()'));
    expect(init, contains('unawaited(_store.sync.recordPhase8AccountingMutationForSync())'));
    expect(dispose, contains('AccountingService.setMutationListener(null)'));

    final missingDatabaseGuard =
        capture.indexOf('if (SqliteMigrationManager.database == null) return');
    expect(missingDatabaseGuard, greaterThanOrEqualTo(0));
    expect(missingDatabaseGuard, lessThan(capture.indexOf('_ensureSyncDataLoaded()')));
    expect(missingDatabaseGuard, lessThan(capture.indexOf('_loadPhase8AccountingSyncCursor()')));
    expect(missingDatabaseGuard, lessThan(capture.indexOf('_recordSyncChange(')));
  });
}
