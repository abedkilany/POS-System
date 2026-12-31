import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

void main() {
  test('Google Drive backup settings require an authorized backup section', () {
    final source = readDartLibrarySource('lib/features/settings/settings_page.dart');
    final build = extractDartMethodSource(
      source,
      'Widget build(BuildContext context)',
    );
    final backupSection = extractDartBlockAfter(
      build,
      'if (canAccessBackupSettings)',
    );
    final backupCards = extractDartMethodSource(
      source,
      'List<Widget> _backupCards(BuildContext context)',
    );

    expect(
      build,
      contains('final canAccessBackupSettings = store.security.hasAnyPermission(<String>{'),
    );
    expect(build, contains('AppPermission.backupExport'));
    expect(build, contains('AppPermission.backupRestore'));
    expect(build, contains('AppPermission.backupManage'));
    expect(backupSection, contains('_settingsList(context, _backupCards(context))'));
    expect(backupCards, contains('_GoogleDriveBackupSettingsCard(store: store)'));
  });
}
