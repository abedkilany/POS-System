import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

String _source(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

Future<void> _grantBackupManage(M03Fixture fixture) =>
    fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'r12-sys029-actor',
        fullName: 'R12 SYS-029 actor',
        username: 'r12-sys029-actor',
        passwordHash: '',
        roleId: 'r12-sys029-role',
      ),
      currentRole: 'r12-sys029-role',
      permissions: {
        AppPermission.backupManage,
        AppPermission.backupExport,
      },
      rememberLogin: false,
    );

GoogleDriveBackupSettings _driveSettings({
  required String clientId,
  required String folderId,
  required int dailyCount,
}) =>
    GoogleDriveBackupSettings(
      enabled: false,
      clientId: clientId,
      clientSecret: '',
      folderId: folderId,
      refreshToken: '',
      accessToken: '',
      accessTokenExpiresAt: null,
      dailyCount: dailyCount,
      weeklyCount: 4,
      monthlyCount: 3,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Drive settings saves serialize and atomically commit scalar values',
      () {
    final source = _source(
        'lib/core/services/google_drive_backup_service_split_02.dart');
    final save = _method(source, 'static Future<void> saveSettings(');
    final persist =
        _method(source, 'static Future<void> _persistSettings(');

    expect(save, contains('_settingsWriteTail.then((_) => _persistSettings(settings))'));
    expect(save, contains('_settingsWriteTail = operation.catchError'));
    expect(persist, contains('LocalDatabaseService.setScalarStringsAtomically('));
    expect(persist, contains('previousSecrets'));
    expect(persist, contains('previousLegacySecrets'));
    expect(persist, contains('Error.throwWithStackTrace(error, stackTrace)'));
  });

  test('overlapping Drive settings saves keep one complete final snapshot',
      () async {
    final fixture = await M03Fixture.open();
    final first = _driveSettings(
      clientId: 'r12-first-client',
      folderId: 'r12-first-folder',
      dailyCount: 11,
    );
    final second = _driveSettings(
      clientId: 'r12-second-client',
      folderId: 'r12-second-folder',
      dailyCount: 22,
    );

    await Future.wait(<Future<void>>[
      GoogleDriveBackupService.saveSettings(first),
      GoogleDriveBackupService.saveSettings(second),
    ]);

    final saved = await GoogleDriveBackupService.loadSettings();
    expect(
      (
        saved.clientId,
        saved.folderId,
        saved.dailyCount,
        saved.weeklyCount,
        saved.monthlyCount,
      ),
      (
        second.clientId,
        second.folderId,
        second.dailyCount,
        second.weeklyCount,
        second.monthlyCount,
      ),
    );
    expect(saved.clientSecret, isEmpty);
    expect(fixture.store.runtime.identity.isHost, isTrue);
  });

  testWidgets(
    'Drive settings form reports a late scalar failure without a partial save',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixture = (await tester.runAsync(M03Fixture.open))!;
      final before = _driveSettings(
        clientId: 'r12-before-client',
        folderId: 'r12-before-folder',
        dailyCount: 8,
      ).copyWith(
        clientSecret: 'r12-before-client-secret',
        refreshToken: 'r12-before-refresh-token',
        accessToken: 'r12-before-access-token',
      );
      await _grantBackupManage(fixture);
      await GoogleDriveBackupService.saveSettings(before);
      const legacySecretPreimage = 'r12-legacy-client-secret';
      const legacyRefreshPreimage = 'r12-legacy-refresh-token';
      const legacyAccessPreimage = 'r12-legacy-access-token';
      await LocalDatabaseService.setString(
        'google_drive_backup_client_secret_v1',
        legacySecretPreimage,
      );
      await LocalDatabaseService.setString(
        'google_drive_backup_refresh_token_v1',
        legacyRefreshPreimage,
      );
      await LocalDatabaseService.setString(
        'google_drive_backup_access_token_v1',
        legacyAccessPreimage,
      );

      const triggerName = 'r12_sys029_late_folder_write_failure';
      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER $triggerName BEFORE INSERT ON settings
        WHEN NEW.key = 'google_drive_backup_folder_id_v1'
        BEGIN SELECT RAISE(ABORT, 'r12 sys029 folder write fault'); END
      ''');
      try {
        await tester.pumpWidget(m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )));
        await tester.pumpAndSettle();
        var tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
        await tester.tap(find.text(tr.text('settings_backups')));
        await tester.pumpAndSettle();
        tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
        final header = find.text(tr.text('google_drive_backup'));
        await tester.ensureVisible(header);
        await tester.tap(header);
        await tester.pumpAndSettle();
        for (var index = 0; index < 5; index += 1) {
          await tester.longPress(header);
          await tester.pumpAndSettle();
        }

        Finder field(String label) => find.byWidgetPredicate(
              (widget) =>
                  widget is TextField && widget.decoration?.labelText == label,
            );
        final clientId = field(tr.text('google_oauth_client_id'));
        final folderId = field(tr.text('drive_folder_id_optional'));
        await tester.ensureVisible(clientId);
        await tester.enterText(clientId, 'r12-after-client');
        await tester.enterText(folderId, 'r12-after-folder');
        final save = find.widgetWithText(
          OutlinedButton,
          tr.text('save_backup_settings'),
        ).last;
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();

        final saved = await GoogleDriveBackupService.loadSettings();
        expect(
          (
            saved.clientId,
            saved.folderId,
            saved.dailyCount,
            saved.clientSecret,
            saved.refreshToken,
            saved.accessToken,
          ),
          (
            before.clientId,
            before.folderId,
            before.dailyCount,
            before.clientSecret,
            before.refreshToken,
            before.accessToken,
          ),
        );
        expect(
          (
            LocalDatabaseService.getString(
                'google_drive_backup_client_secret_v1'),
            LocalDatabaseService.getString(
                'google_drive_backup_refresh_token_v1'),
            LocalDatabaseService.getString(
                'google_drive_backup_access_token_v1'),
          ),
          (
            legacySecretPreimage,
            legacyRefreshPreimage,
            legacyAccessPreimage,
          ),
        );
        expect(fixture.store.runtime.identity.isHost, isTrue);
        tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
        final failurePrefix =
            tr.text('could_not_save_google_drive_settings').split('{').first;
        expect(find.textContaining(failurePrefix), findsOneWidget);
      } finally {
        await fixture.database.customStatement('DROP TRIGGER $triggerName');
      }
    },
  );
}
