import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _FixtureFilePicker extends FilePicker {
  _FixtureFilePicker(this.payload);

  final Uint8List payload;
  FileType? requestedType;
  List<String>? requestedExtensions;
  bool? requestedWithData;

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
    requestedType = type;
    requestedExtensions = allowedExtensions;
    requestedWithData = withData;
    return FilePickerResult(<PlatformFile>[
      PlatformFile(
        name: 'client-secrets.json',
        size: payload.length,
        bytes: payload,
      ),
    ]);
  }
}

Widget _settingsApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(
        body: SettingsPage(
          store: store,
          themeMode: ThemeMode.light,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
        ),
      ),
    );

Future<void> _openDriveSettings(WidgetTester tester, AppStore store) async {
  tester.view.physicalSize = const Size(1400, 1200);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(_settingsApp(store));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Backups'));
  await tester.pumpAndSettle();
  final header = find.text('Google Drive backup');
  await tester.ensureVisible(header);
  await tester.pumpAndSettle();
  await tester.tap(header);
  await tester.pumpAndSettle();
}

Future<void> _unlockCredentialImport(WidgetTester tester) async {
  final header = find.text('Google Drive backup');
  for (var tap = 0; tap < 5; tap++) {
    await tester.longPress(header);
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.text('Import Google credentials file'));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('credential import saves installed JSON fields locally',
      (tester) async {
    final store = await support.readyPhase5SqliteStore();
    final previousPicker = FilePicker.platform;
    final picker = _FixtureFilePicker(Uint8List.fromList(utf8.encode(
      '{"installed":{"client_id":"  imported-client-id ","client_secret":" imported-client-secret "}}',
    )));
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previousPicker);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openDriveSettings(tester, store);
    await _unlockCredentialImport(tester);
    await tester.tap(find.text('Import Google credentials file'));
    await tester.pumpAndSettle();

    final saved = await GoogleDriveBackupService.loadSettings();
    expect(picker.requestedType, FileType.custom);
    expect(picker.requestedExtensions, <String>['json']);
    expect(picker.requestedWithData, isTrue);
    expect(saved.clientId, 'imported-client-id');
    expect(saved.clientSecret, 'imported-client-secret');
    expect(
      LocalDatabaseService.getString('google_drive_backup_client_id_v1'),
      'imported-client-id',
    );
    expect(
      await LocalDatabaseService.readSecureString(
          'google_drive_backup_client_secret_v1'),
      'imported-client-secret',
    );
    expect(saved.refreshToken, isEmpty);
    expect(saved.accessToken, isEmpty);
  });

  testWidgets('malformed credentials file leaves existing settings unchanged',
      (tester) async {
    final store = await support.readyPhase5SqliteStore();
    await GoogleDriveBackupService.saveSettings(
      const GoogleDriveBackupSettings(
        enabled: false,
        clientId: 'existing-client-id',
        clientSecret: 'existing-client-secret',
        folderId: 'existing-folder',
        refreshToken: '',
        accessToken: '',
        accessTokenExpiresAt: null,
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      ),
    );
    final previousPicker = FilePicker.platform;
    FilePicker.platform =
        _FixtureFilePicker(Uint8List.fromList(utf8.encode('{malformed')));
    addTearDown(() => FilePicker.platform = previousPicker);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openDriveSettings(tester, store);
    await _unlockCredentialImport(tester);
    await tester.tap(find.text('Import Google credentials file'));
    await tester.pumpAndSettle();

    final after = await GoogleDriveBackupService.loadSettings();
    expect(after.clientId, 'existing-client-id');
    expect(after.clientSecret, 'existing-client-secret');
    expect(after.folderId, 'existing-folder');
    expect(after.isAuthorized, isFalse);
  });

  testWidgets('copy Drive folder link emits the exact configured URL',
      (tester) async {
    final store = await support.readyPhase5SqliteStore();
    await GoogleDriveBackupService.saveSettings(
      const GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'fixture-client-id',
        clientSecret: 'fixture-client-secret',
        folderId: 'drive-folder-w17',
        refreshToken: 'fixture-refresh-token',
        accessToken: '',
        accessTokenExpiresAt: null,
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      ),
    );
    String? copiedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copiedText = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openDriveSettings(tester, store);
    final copyButton = find.text('Copy Drive folder link');
    await tester.ensureVisible(copyButton);
    await tester.tap(copyButton);
    await tester.pumpAndSettle();

    expect(copiedText, 'https://drive.google.com/drive/folders/drive-folder-w17');
  });
}
