import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _source(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test('local automatic backup runs only when the host schedule is due', () {
    final source =
        _source('lib/core/services/local_auto_backup_service_io.dart');
    final runDue = _method(source, 'static Future<void> runDueBackup(');

    expect(runDue, contains('if (_isRunning || kIsWeb)'));
    expect(runDue, contains('if (store.runtime.identity.isClient)'));
    expect(runDue, contains('if (!settings.enabled)'));
    expect(runDue, contains('DateTime(now.year, now.month, now.day, 2)'));
    expect(runDue, contains('await _hasDailyForDate(settings, now)'));
    expect(runDue, contains("reason: 'auto'"));
    expect(runDue, contains('await createBackupNow('));
  });

  test('automatic backup serializes the encrypted restore payload and success',
      () {
    final source =
        _source('lib/core/services/local_auto_backup_service_io.dart');
    final create =
        _method(source, 'static Future<File> createBackupNow(');
    final zip = _method(source, 'List<int> _buildZipBytesInIsolate(');

    expect(
      create,
      contains('store.recovery.exportEncryptedBackupJson(recoverySecret)'),
    );
    expect(create, contains("'backupJson': encryptedBackup"));
    expect(create, contains("'reason': reason"));
    expect(create, contains('await dailyFile.writeAsBytes(bytes, flush: true)'));
    expect(create.indexOf('await dailyFile.writeAsBytes'),
        lessThan(create.indexOf('_lastSuccessKey')));
    expect(zip, contains("'type': 'local-auto-backup'"));
    expect(zip, contains("'content': 'backup.json'"));
    expect(zip, contains("'encrypted': true"));
    expect(
      zip,
      contains("ArchiveFile('backup.json', backupBytes.length, backupBytes)"),
    );
    expect(
      zip,
      contains("ArchiveFile('manifest.json', manifestBytes.length, manifestBytes)"),
    );
  });
}
