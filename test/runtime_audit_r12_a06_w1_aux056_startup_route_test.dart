import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'R12-A06-W1 AUX-056 startup route gates and maps update service boundaries',
    () {
      // Source witness only: release-mode MainShell startup is not executed.
      final shell = readDartLibrarySource('lib/app_split_02.dart');
      final init = _method(shell, 'void initState()');
      final check = _method(shell, 'Future<void> _checkForUpdates()');

      expect(init, contains('unawaited(_checkForUpdates())'));
      expect(
        check,
        contains(
          'if (!kReleaseMode || !_updateService.isSupported || _checkingForUpdate)',
        ),
      );
      expect(check, contains('await _updateService.checkForUpdate()'));
      expect(
        shell,
        contains('final state = AppUpdateService.status.value'),
      );
      expect(shell, contains('getAppUpdateService()'));

      final serviceEntry =
          readDartFileSource('lib/core/services/app_update_service.dart');
      expect(serviceEntry, contains("export 'app_update_service_stub.dart'"));
      expect(
        serviceEntry,
        contains("if (dart.library.io) 'app_update_service_io.dart'"),
      );

      final service = readDartFileSource(
        'lib/core/services/app_update_service_io.dart',
      );
      final fetch = _method(service, 'Future<AppUpdateInfo?> fetchLatest()');
      final checkService =
          _method(service, 'Future<AppUpdateInfo?> checkForUpdate()');
      final restore = _method(
        service,
        'Future<String?> getDownloadedInstallerPath(AppUpdateInfo update)',
      );
      final clear = _method(service, 'Future<void> clearDownloadedUpdate()');

      expect(fetch, contains("if (response.statusCode == 404) return null"));
      expect(fetch, contains("if (decoded is! Map)"));
      expect(
        fetch,
        contains('update.version.isEmpty || !update.hasWindowsInstaller'),
      );
      expect(checkService, contains('final update = await fetchLatest()'));
      expect(checkService, contains('update.isNewerThan(AppBrand.versionName'));
      expect(checkService, contains('getDownloadedInstallerPath(update)'));
      expect(checkService, contains('status.value = status.value.copyWith'));
      expect(checkService, contains('lastError: error.toString()'));

      expect(
        restore,
        contains('LocalDatabaseService.getString(_downloadRecordKey)'),
      );
      expect(restore, contains('final file = File(record.installerPath)'));
      expect(restore, contains('if (!await file.exists())'));
      expect(
        clear,
        contains('LocalDatabaseService.deleteString(_downloadRecordKey)'),
      );

      final stub =
          readDartFileSource('lib/core/services/app_update_service_stub.dart');
      expect(stub, contains('bool get isSupported => false;'));
      expect(
        stub,
        contains('Future<AppUpdateInfo?> checkForUpdate() async => null;'),
      );
    },
  );
}
