import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'SYS-027 local backup settings save and reload use the same durable keys',
    () {
      final widget = _library('lib/features/settings/settings_page_backup_widgets.dart');
      final service = _library('lib/core/services/local_auto_backup_service_io.dart');
      final saveFromSettings = _method(widget, 'Future<void> _save({bool? enabled})');
      final initState = _method(widget, 'void initState()');
      final loadFromSettings = _method(widget, 'Future<void> _load()');
      final saveSettings = _method(service, 'static Future<void> saveSettings(');
      final loadSettings = _method(service, 'static Future<LocalAutoBackupSettings> loadSettings()');

      expect(saveFromSettings, contains('await LocalAutoBackupService.saveSettings(next)'));
      expect(initState, contains('_load()'));
      expect(loadFromSettings, contains('await LocalAutoBackupService.loadSettings()'));
      expect(loadFromSettings, contains('_pathController.text = settings.locationPath'));
      expect(loadFromSettings, contains('_dailyController.text = settings.dailyCount.toString()'));
      expect(loadFromSettings, contains('_weeklyController.text = settings.weeklyCount.toString()'));
      expect(loadFromSettings, contains('_monthlyController.text = settings.monthlyCount.toString()'));

      for (final key in const [
        '_enabledKey',
        '_locationKey',
        '_dailyCountKey',
        '_weeklyCountKey',
        '_monthlyCountKey',
      ]) {
        expect(saveSettings, contains('LocalDatabaseService.setString(\n        $key'));
        expect(loadSettings, contains(key));
      }
      expect(loadSettings, contains('LocalDatabaseService.getString(_enabledKey)'));
      expect(loadSettings, contains('LocalDatabaseService.getString(_locationKey)'));
      expect(saveSettings, contains('settings.dailyCount.clamp(1, 365)'));
      expect(saveSettings, contains('settings.weeklyCount.clamp(1, 52)'));
      expect(saveSettings, contains('settings.monthlyCount.clamp(1, 24)'));
    },
  );
}
