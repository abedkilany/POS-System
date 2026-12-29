import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

GoogleDriveBackupSettings input(String label) => GoogleDriveBackupSettings(
  enabled: true, clientId: '$label-client', clientSecret: '$label-secret',
  folderId: '$label-folder', refreshToken: '$label-refresh',
  accessToken: '$label-access', accessTokenExpiresAt: DateTime.utc(2030, 1, 1),
  dailyCount: 7, weeklyCount: 4, monthlyCount: 3,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('SYS-029 and SYS-031 late SQLite failure preserves complete settings and secrets', () async {
    final secure = <String, String>{};
    final fixture = await M03Fixture.open(secureStorageValues: secure);
    final first = input('initial');
    await GoogleDriveBackupService.saveSettings(first);
    final preimage = Map<String, String>.of(secure);
    await fixture.database.customStatement("""
      CREATE TEMP TRIGGER r13_drive_fault BEFORE INSERT ON settings
      WHEN NEW.key = 'google_drive_backup_monthly_count_v1'
      BEGIN SELECT RAISE(ABORT, 'r13 drive scalar fault'); END
    """);
    try {
      await expectLater(GoogleDriveBackupService.saveSettings(input('next')),
          throwsA(predicate((Object error) => error.toString().contains('r13 drive scalar fault'))));
      expect(secure, preimage);
      expect((await GoogleDriveBackupService.loadSettings()).clientId, first.clientId);
      await expectLater(GoogleDriveBackupService.disconnect(), throwsA(isA<Exception>()));
      expect(secure, preimage);
      expect((await GoogleDriveBackupService.loadSettings()).enabled, isTrue);
      expect(GoogleDriveBackupService.requiresSettingsRecovery, isFalse);
    } finally {
      await fixture.database.customStatement('DROP TRIGGER r13_drive_fault');
    }
    await Future.wait([
      GoogleDriveBackupService.saveSettings(input('one')),
      GoogleDriveBackupService.saveSettings(input('two')),
    ]);
    final saved = await GoogleDriveBackupService.loadSettings();
    expect(saved.clientId, 'two-client');
    expect(saved.folderId, 'two-folder');
    expect(saved.clientSecret, 'two-secret');
    expect(saved.refreshToken, 'two-refresh');
    expect(saved.accessToken, 'two-access');
    for (final key in ['client_secret', 'refresh_token', 'access_token']) {
      expect(LocalDatabaseService.getString('google_drive_backup_${key}_v1'), isNull);
    }
  });

  test('SYS-029.failure secure write fault preserves scalar mirrors and secrets, then permits retry', () async {
    final secure = <String, String>{};
    final fixture = await M03Fixture.open(secureStorageValues: secure);
    await GoogleDriveBackupService.saveSettings(input('initial'));
    final before = Map<String, String>.of(secure);
    Future<List<Map<String, Object?>>> scalars(String table) async =>
        (await fixture.database.customSelect(
          "SELECT key, value FROM $table WHERE key LIKE 'google_drive_backup_%' ORDER BY key",
        ).get()).map((row) => row.data).toList();
    final settingsBefore = await scalars('settings');
    final mirrorBefore = await scalars('local_key_values');
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var failOnce = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      final key = args['key'];
      if (failOnce && call.method == 'write' && key == 'google_drive_backup_access_token_v1') {
        failOnce = false;
        throw PlatformException(code: 'r14-test', message: 'secure write fault');
      }
      switch (call.method) {
        case 'read': return secure[key];
        case 'write': secure[key as String] = args['value'] as String; return null;
        case 'delete': secure.remove(key); return null;
        case 'readAll': return Map<String, String>.of(secure);
        case 'containsKey': return secure.containsKey(key);
      }
      throw MissingPluginException(call.method);
    });
    await expectLater(GoogleDriveBackupService.saveSettings(input('next')),
        throwsA(isA<PlatformException>()));
    expect(failOnce, isFalse);
    expect(secure, before);
    expect(await scalars('settings'), settingsBefore);
    expect(await scalars('local_key_values'), mirrorBefore);
    expect((await GoogleDriveBackupService.loadSettings()).clientId, 'initial-client');
    expect(GoogleDriveBackupService.requiresSettingsRecovery, isFalse);
    await GoogleDriveBackupService.saveSettings(input('next'));
    final saved = await GoogleDriveBackupService.loadSettings();
    expect(saved.clientId, 'next-client');
    expect(saved.clientSecret, 'next-secret');
    expect(saved.refreshToken, 'next-refresh');
    expect(saved.accessToken, 'next-access');
  });

  test('SYS-029.failure ambiguous secure rollback blocks use until explicit disconnected recovery', () async {
    final secure = <String, String>{};
    final fixture = await M03Fixture.open(secureStorageValues: secure);
    await GoogleDriveBackupService.saveSettings(input('initial'));
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var inject = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      final key = args['key'];
      if (inject && call.method == 'write' &&
          (key == 'google_drive_backup_access_token_v1' ||
           (key == 'google_drive_backup_client_secret_v1' && args['value'] == 'initial-secret'))) {
        throw PlatformException(code: 'r14-test', message: 'injected secure compensation fault');
      }
      switch (call.method) {
        case 'read': return secure[key];
        case 'write': secure[key as String] = args['value'] as String; return null;
        case 'delete': secure.remove(key); return null;
        case 'readAll': return Map<String, String>.of(secure);
        case 'containsKey': return secure.containsKey(key);
      }
      throw MissingPluginException(call.method);
    });
    await expectLater(GoogleDriveBackupService.saveSettings(input('next')),
        throwsA(isA<PlatformException>()));
    expect(GoogleDriveBackupService.requiresSettingsRecovery, isTrue);
    for (final table in ['settings', 'local_key_values']) {
      final row = await fixture.database.customSelect(
        "SELECT value FROM $table WHERE key = 'google_drive_settings_recovery_v1'",
      ).getSingle();
      expect(row.data['value'], 'true');
    }
    await expectLater(GoogleDriveBackupService.loadSettings(), throwsStateError);
    inject = false;
    await GoogleDriveBackupService.recoverDisconnectedSettings();
    expect(GoogleDriveBackupService.requiresSettingsRecovery, isFalse);
    final recovered = await GoogleDriveBackupService.loadSettings();
    expect(recovered.enabled, isFalse);
    expect(recovered.clientId, 'initial-client');
    expect(recovered.refreshToken, isEmpty);
    expect(recovered.accessToken, isEmpty);
    await GoogleDriveBackupService.saveSettings(input('next'));
    expect((await GoogleDriveBackupService.loadSettings()).enabled, isTrue);
  });

  test('SYS-031 secure delete fault is propagated without reporting disconnect', () async {
    final secure = <String, String>{};
    await M03Fixture.open(secureStorageValues: secure);
    await GoogleDriveBackupService.saveSettings(input('initial'));
    final before = Map<String, String>.of(secure);
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      final key = args['key'];
      if (call.method == 'delete' && key == 'google_drive_backup_access_token_v1') {
        throw PlatformException(code: 'r13-test', message: 'secure delete fault');
      }
      switch (call.method) {
        case 'read': return secure[key];
        case 'write': secure[key as String] = args['value'] as String; return null;
        case 'delete': secure.remove(key); return null;
        case 'readAll': return Map<String, String>.of(secure);
        case 'containsKey': return secure.containsKey(key);
      }
      throw MissingPluginException(call.method);
    });
    await expectLater(GoogleDriveBackupService.disconnect(), throwsA(isA<PlatformException>()));
    expect(secure, before);
    expect((await GoogleDriveBackupService.loadSettings()).enabled, isTrue);
  });
}
