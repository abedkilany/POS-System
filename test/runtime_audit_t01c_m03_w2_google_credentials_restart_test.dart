import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _CredentialsPicker extends FilePicker {
  _CredentialsPicker(this.result);

  final FilePickerResult result;
  var requests = 0;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    requests += 1;
    return result;
  }
}


class _DelayedCredentialsPicker extends FilePicker {
  final requests = <Completer<FilePickerResult?>>[
    Completer<FilePickerResult?>(),
    Completer<FilePickerResult?>(),
  ];
  var requestCount = 0;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) {
    final index = requestCount++;
    return requests[index].future;
  }
}

void main() {
  testWidgets(
    'SYS-041 overlapping Google credential imports remain separate actions',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final originalPicker = FilePicker.platform;
      final picker = _DelayedCredentialsPicker();
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = originalPicker);
      await tester.pumpWidget(m03App(SettingsPage(
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
        store: fixture.store,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_backups')));
      await tester.pumpAndSettle();
      final driveHeader = find.text(tr.text('google_drive_backup'));
      await tester.ensureVisible(driveHeader);
      await tester.tap(driveHeader);
      await tester.pumpAndSettle();
      for (var tap = 0; tap < 5; tap += 1) {
        await tester.longPress(driveHeader);
        await tester.pumpAndSettle();
      }
      final importButton = find.widgetWithText(
        OutlinedButton,
        tr.text('import_google_credentials_file'),
      );
      await tester.tap(importButton);
      await tester.pump();
      await tester.tap(importButton);
      await tester.pump();
      expect(picker.requestCount, 2);

      const contents =
          '{"installed":{"client_id":"m03-concurrent-id.apps.googleusercontent.com",'
          '"client_secret":"m03-concurrent-secret"}}';
      final result = FilePickerResult(<PlatformFile>[
        PlatformFile(
          name: 'm03-concurrent-client.json',
          size: utf8.encode(contents).length,
          bytes: Uint8List.fromList(utf8.encode(contents)),
        ),
      ]);
      picker.requests[0].complete(result);
      picker.requests[1].complete(result);
      await tester.pumpAndSettle();
      final saved = await GoogleDriveBackupService.loadSettings();
      expect(saved.clientId, 'm03-concurrent-id.apps.googleusercontent.com');
      expect(saved.clientSecret, 'm03-concurrent-secret');
    },
  );

  testWidgets(
    'SYS-041 backup-export-only actor can import Google credentials',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-backup-export-only',
          fullName: 'M03 backup export only',
          username: 'm03-backup-export-only',
          passwordHash: '',
          roleId: 'm03-backup-export-only',
        ),
        currentRole: 'm03-backup-export-only',
        permissions: const <String>{AppPermission.backupExport},
        rememberLogin: false,
      );
      final originalPicker = FilePicker.platform;
      final picker = _CredentialsPicker(
        FilePickerResult(<PlatformFile>[
          PlatformFile(
            name: 'm03-limited-admin.json',
            size: utf8.encode(
              '{"installed":{"client_id":"m03-limited-id.apps.googleusercontent.com",'
              '"client_secret":"m03-limited-secret"}}',
            ).length,
            bytes: Uint8List.fromList(utf8.encode(
              '{"installed":{"client_id":"m03-limited-id.apps.googleusercontent.com",'
              '"client_secret":"m03-limited-secret"}}',
            )),
          ),
        ]),
      );
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = originalPicker);

      await tester.pumpWidget(m03App(SettingsPage(
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
        store: fixture.store,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_backups')));
      await tester.pumpAndSettle();
      final driveHeader = find.text(tr.text('google_drive_backup'));
      await tester.ensureVisible(driveHeader);
      await tester.tap(driveHeader);
      await tester.pumpAndSettle();
      for (var tap = 0; tap < 5; tap += 1) {
        await tester.longPress(driveHeader);
        await tester.pumpAndSettle();
      }
      expect(fixture.store.security.hasPermission(AppPermission.backupManage),
          isFalse);
      final importButton = find.widgetWithText(
        OutlinedButton,
        tr.text('import_google_credentials_file'),
      );
      expect(importButton, findsOneWidget);
      expect(tester.widget<OutlinedButton>(importButton).onPressed, isNotNull);
      await tester.tap(importButton);
      await tester.pumpAndSettle();
      expect(picker.requests, 1);
      final saved = await GoogleDriveBackupService.loadSettings();
      expect(saved.clientId, 'm03-limited-id.apps.googleusercontent.com');
      expect(saved.clientSecret, 'm03-limited-secret');
    },
  );

  testWidgets(
    'M03 replayed Google credential import remains after a fresh fixture reopen',
    (tester) async {
      m03UseWideView(tester);
      final directory = Directory.systemTemp.createTempSync(
        'm03-w2-google-credentials-restart-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final databaseFile = File('${directory.path}/settings.sqlite');
      final secureValues = <String, String>{};
      final originalPicker = FilePicker.platform;
      final picker = _CredentialsPicker(
        FilePickerResult(<PlatformFile>[
          PlatformFile(
            name: 'm03-client.json',
            size: utf8.encode(
              '{"installed":{"client_id":"m03-client-id.apps.googleusercontent.com",'
              '"client_secret":"m03-client-secret"}}',
            ).length,
            bytes: Uint8List.fromList(utf8.encode(
              '{"installed":{"client_id":"m03-client-id.apps.googleusercontent.com",'
              '"client_secret":"m03-client-secret"}}',
            )),
          ),
        ]),
      );
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = originalPicker);

      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      addTearDown(() => fixture.close());
      await tester.pumpWidget(m03App(SettingsPage(
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
        store: fixture.store,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_backups')));
      await tester.pumpAndSettle();
      final driveHeader = find.text(tr.text('google_drive_backup'));
      await tester.ensureVisible(driveHeader);
      await tester.pumpAndSettle();
      await tester.tap(driveHeader);
      await tester.pumpAndSettle();
      for (var tap = 0; tap < 5; tap += 1) {
        await tester.longPress(driveHeader);
        await tester.pumpAndSettle();
      }
      final importButton = find.widgetWithText(
        OutlinedButton,
        tr.text('import_google_credentials_file'),
      );
      expect(importButton, findsOneWidget);
      await tester.tap(importButton);
      await tester.pumpAndSettle();
      expect(picker.requests, 1);

      for (var tap = 0; tap < 5; tap += 1) {
        await tester.longPress(driveHeader);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.widgetWithText(
        OutlinedButton,
        tr.text('import_google_credentials_file'),
      ));
      await tester.pumpAndSettle();
      expect(picker.requests, 2);

      final beforeReopen = await GoogleDriveBackupService.loadSettings();
      expect(beforeReopen.clientId, 'm03-client-id.apps.googleusercontent.com');
      expect(beforeReopen.clientSecret, 'm03-client-secret');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;

      final afterReopen = await GoogleDriveBackupService.loadSettings();
      expect(afterReopen.clientId, beforeReopen.clientId);
      expect(afterReopen.clientSecret, beforeReopen.clientSecret);
      expect(afterReopen.clientId, 'm03-client-id.apps.googleusercontent.com');
      expect(afterReopen.clientSecret, 'm03-client-secret');
    },
  );
}
