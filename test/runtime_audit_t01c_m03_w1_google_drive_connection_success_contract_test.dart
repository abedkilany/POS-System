import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

void main() {
  test('Google Drive connect publishes the successful connection state', () {
    final source = readDartLibrarySource(
      'lib/features/settings/settings_page_backup_widgets.dart',
    );
    final drive = source.substring(
      source.indexOf('class _GoogleDriveBackupSettingsCardState'),
    );
    final connect = extractDartMethodSource(
      drive,
      'Future<void> _startConnect()',
    );

    expect(connect, contains('GoogleDriveBackupService.connectWithServer(settings)'));
    expect(connect, contains('if (!mounted) return'));
    expect(connect, contains('_settings = next;'));
    expect(connect, contains('_saving = false;'));
    expect(connect, contains('_hasChanges = false;'));
    expect(connect, contains('google_drive_connected'));
  });
}
