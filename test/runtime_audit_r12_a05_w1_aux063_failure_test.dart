import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test('R12 AUX-063 startup blocks stock after cutover failure', () {
    final startupSource = _library('lib/data/app_store_startup_migrations.dart');
    final startup = _method(
      startupSource,
      'Future<void> initialize({bool hydrateHeavyData = true})',
    );
    final closureService =
        _library('lib/core/services/unified_batch_phase4_closure_service.dart');
    final markBlocked = _method(closureService, 'Future<void> markBlocked(');
    final inventoryPosting =
        _library('lib/core/services/inventory_posting_service.dart');

    final closeIndex = startup.indexOf('await phase4Service.close(');
    final costingSettingIndex = startup.indexOf(
      'await LocalDatabaseService.setString(\n'
      '                AppStore._inventoryCostingMethodKey,',
    );
    final catchIndex = startup.indexOf('} catch (error, stackTrace) {');
    expect(closeIndex, greaterThanOrEqualTo(0));
    expect(costingSettingIndex, greaterThan(closeIndex));
    expect(catchIndex, greaterThan(costingSettingIndex));
    expect(startup, contains('unifiedBatchPhase4Blocked = true'));
    expect(startup, contains('await phase4Service.markBlocked(error: error)'));
    expect(startup, contains('!unifiedBatchPhase4Blocked'));

    expect(markBlocked, contains("_writeMeta(closureStateMetaKey, 'blocked', at)"));
    expect(inventoryPosting, contains("if (phaseState == 'blocked')"));
    expect(inventoryPosting, contains("'error_unified_batch_phase4_blocked'"));
  });
}
