import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'R12-A06-W1 AUX-056 startup retry is guarded and restores a saved artifact',
    () {
      // Source witness only: kReleaseMode is a compile-time gate, so this does
      // not execute MainShell startup. F1-03 has the file-backed reopen witness.
      final shell = readDartLibrarySource('lib/app_split_02.dart');
      final init = _method(shell, 'void initState()');
      final check = _method(shell, 'Future<void> _checkForUpdates()');
      final listener = extractDartBlockAfter(
        shell,
        '_updateStatusListener = () {',
      );

      expect(init, contains('unawaited(_checkForUpdates())'));
      expect(
        check,
        contains(
          'if (!kReleaseMode || !_updateService.isSupported || _checkingForUpdate)',
        ),
      );
      expect(check, contains('setState(() => _checkingForUpdate = true)'));
      expect(check, contains('await _updateService.checkForUpdate()'));
      expect(check, contains('_updateService.getDownloadedInstallerPath(update)'));
      expect(check, contains('await _updateService.clearDownloadedUpdate()'));
      expect(check, contains('finally'));
      expect(check, contains('_checkingForUpdate = false'));
      expect(check, isNot(contains('_updateService.downloadUpdate(')));
      expect(check, isNot(contains('_updateService.launchInstaller(')));
      expect(listener, contains('final state = AppUpdateService.status.value'));
      expect(listener, contains('_checkingForUpdate = state.checking'));

      final service = readDartFileSource(
        'lib/core/services/app_update_service_io.dart',
      );
      final restore = _method(
        service,
        'Future<String?> getDownloadedInstallerPath(AppUpdateInfo update)',
      );
      expect(
        restore,
        contains('LocalDatabaseService.getString(_downloadRecordKey)'),
      );
      expect(restore, contains('record.matches(update)'));
      expect(restore, contains('final file = File(record.installerPath)'));
      expect(restore, contains('if (!await file.exists())'));
      expect(restore, contains('return file.path'));
    },
  );
}
