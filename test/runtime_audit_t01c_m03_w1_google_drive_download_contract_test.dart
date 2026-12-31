import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

void main() {
  test('Google Drive download passes selected bytes to the save path', () {
    final source = readDartLibrarySource(
      'lib/features/settings/settings_page_backup_widgets.dart',
    );
    final drive = source.substring(
      source.indexOf('class _GoogleDriveBackupSettingsCardState'),
    );
    final download = extractDartMethodSource(
      drive,
      'Future<void> _downloadFromDrive()',
    );

    expect(download, contains('GoogleDriveBackupService.listBackupFiles('));
    expect(download, contains('if (files.isEmpty)'));
    expect(download, contains('if (selected == null) return;'));
    expect(
      download,
      contains('GoogleDriveBackupService.downloadBackupFile(selected,'),
    );
    expect(download, contains('filename: selected.name'));
    expect(download, contains('bytes: bytes'));
    expect(download, contains('google_drive_backup_downloaded'));
  });
}
