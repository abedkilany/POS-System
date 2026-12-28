import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test('R12 AUX-058 close request guards and drains before SQLite shutdown', () {
    final source = _library('lib/app_split_01.dart');
    final request = _method(
      source,
      'Future<void> _handleWindowLifecycleCall(MethodCall call)',
    );
    final close = _method(source, 'Future<void> _gracefulShutdownAndCloseWindow()');
    final drain = _method(source, 'Future<void> _drainAndCloseStorage()');

    expect(request, contains("call.method == 'requestClose'"));
    expect(request, contains('if (guard != null && !await guard())'));
    expect(request, contains("invokeMethod<void>('cancelClose')"));

    expect(close, contains('if (_shutdownInProgress) return'));
    expect(close, contains('_drainAndCloseStorage().timeout('));
    expect(close, contains('on TimeoutException catch'));
    expect(close, contains('catch (error, stackTrace)'));
    expect(close, contains('Never delete WAL on failure'));
    expect(close, contains("invokeMethod<void>('allowClose')"));

    expect(drain, contains('await _autoSyncController.stop()'));
    expect(drain, contains('_autoDirectSyncController.stop()'));
    expect(drain, contains('await UnifiedSyncFactory.disposeDirect(_store)'));
    expect(drain, contains('await _store.runtime.prepareForShutdown()'));
    expect(drain, contains('await SqliteMigrationManager.shutdown()'));
    expect(
      drain.indexOf('await _autoSyncController.stop()'),
      lessThan(drain.indexOf('_store.runtime.prepareForShutdown()')),
    );
    expect(
      drain.indexOf('_store.runtime.prepareForShutdown()'),
      lessThan(drain.indexOf('SqliteMigrationManager.shutdown()')),
    );
  });
}
