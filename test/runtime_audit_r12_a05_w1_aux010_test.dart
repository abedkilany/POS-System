import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test('R12 AUX-010 startup initializes the store before restoring app settings',
      () {
    final source = _library('lib/app_split_01.dart');
    final initialize = _method(source, 'Future<void> _initializeApp()');
    final storeIndex = initialize.indexOf(
      '_store.runtime.initialize(hydrateHeavyData: false)',
    );
    final themeIndex = initialize.indexOf('_store.runtime.loadThemeMode()');
    final localeIndex = initialize.indexOf('_store.runtime.loadLocale()');

    expect(storeIndex, greaterThanOrEqualTo(0));
    expect(themeIndex, greaterThan(storeIndex));
    expect(localeIndex, greaterThan(themeIndex));
    expect(initialize, contains("_startupError = ''"));
    expect(initialize, contains('catch (error)'));
    expect(initialize, contains('_startupError = error.toString()'));
  });

  test('R12 AUX-010 startup forwards initialized session to sync startup', () {
    final source = _library('lib/app_split_01.dart');
    final initialize = _method(source, 'Future<void> _initializeApp()');
    final startSync = _method(source, 'Future<void> _startSyncAfterLogin()');

    expect(initialize, contains('if (_store.security.activeUser != null)'));
    expect(initialize, contains('unawaited(_startSyncAfterLogin())'));
    expect(startSync, contains('_store.sync.recoverPhase8AccountingSyncAfterStartup()'));
    expect(
      startSync.indexOf('recoverPhase8AccountingSyncAfterStartup'),
      lessThan(startSync.indexOf('_autoSyncController.start()')),
    );
    expect(startSync, contains('unawaited(_autoSyncController.start())'));
    expect(startSync, contains('unawaited(_autoDirectSyncController.start())'));
  });
}
