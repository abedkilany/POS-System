import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _source(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test('Backup now coalesces concurrent taps and gates failed settings saves',
      () {
    final source =
        _source('lib/features/settings/settings_page_backup_widgets.dart');
    final local = source.substring(
      source.indexOf('class _AutoLocalBackupSettingsCardState'),
      source.indexOf('class _GoogleDriveBackupSettingsCard'),
    );
    final backupNow = _method(local, 'Future<void> _backupNow()');

    expect(backupNow, contains('if (_backupRunning || !mounted) return'));
    expect(backupNow, contains('setState(() => _backupRunning = true)'));
    expect(backupNow, contains('await _save()'));
    expect(backupNow, contains('if (!mounted || _hasChanges) return'));
    expect(backupNow, contains("reason: 'manual'"));
    expect(backupNow, contains('finally'));
    expect(backupNow, contains('setState(() => _backupRunning = false)'));
    expect(local, contains('disabled || _saving || _backupRunning'));
  });

  test('manual backup removes its artifact when durable success metadata fails',
      () {
    final source =
        _source('lib/core/services/local_auto_backup_service_io.dart');
    final create = _method(source, 'static Future<File> createBackupNow(');
    final manual = create.substring(
      create.indexOf("if (reason == 'manual' || reason == 'disaster_recovery_checkpoint')"),
    );
    final write = manual.indexOf('await file.writeAsBytes(bytes, flush: true)');
    final collision = manual.indexOf('while (await file.exists())');
    final metadata = manual.indexOf('await LocalDatabaseService.setString(');
    final cleanup = manual.indexOf('if (await file.exists()) await file.delete()');

    expect(write, greaterThanOrEqualTo(0));
    expect(collision, greaterThanOrEqualTo(0));
    expect(metadata, greaterThan(write));
    expect(manual.substring(metadata), contains('catch (_)'));
    expect(manual.substring(metadata, cleanup), contains('if (!isRecovery)'));
    expect(cleanup, greaterThan(metadata));
    expect(manual.substring(cleanup), contains('rethrow'));
  });
}
