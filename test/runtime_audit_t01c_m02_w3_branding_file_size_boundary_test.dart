import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _SelectedFilePicker extends FilePicker {
  _SelectedFilePicker(this.result);

  final FilePickerResult? result;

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
  }) async =>
      result;
}

Widget _settings(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(
        body: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.system,
          store: store,
        ),
      ),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W3-SET-005-I-03 oversized branding image is rejected without profile writes',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final originalPicker = FilePicker.platform;
      addTearDown(() => FilePicker.platform = originalPicker);

      final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w3-set005-size-manager',
          fullName: 'W3 SET005 Size Manager',
          username: 'w3-set005-size-manager',
          passwordHash: '',
          roleId: 'w3-set005-size-manager-role',
          extraPermissions: <String>{AppPermission.settingsManage},
        ),
        currentRole: 'w3-set005-size-manager-role',
        permissions: const <String>{AppPermission.settingsManage},
        rememberLogin: false,
      );
      final before = store.runtime.profile;
      final db = SqliteMigrationManager.database!;
      final profileBefore = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final originalJson = profileBefore.read<String>('value');
      FilePicker.platform = _SelectedFilePicker(
        FilePickerResult(<PlatformFile>[
          PlatformFile(
            name: 'oversized.png',
            size: 2 * 1024 * 1024 + 1,
            bytes: Uint8List(2 * 1024 * 1024 + 1),
          ),
        ]),
      );

      await tester.pumpWidget(_settings(store));
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(SettingsPage));
      final tr = AppLocalizations.of(page);
      final brandingCard = find.ancestor(
        of: find.text(tr.text('organization_branding')),
        matching: find.byType(Card),
      ).first;
      final edit = find.descendant(
        of: brandingCard,
        matching: find.widgetWithText(FilledButton, tr.text('edit')),
      );
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      await tester.tap(
        find.descendant(
          of: dialog,
          matching: find.widgetWithText(
            OutlinedButton,
            'Choose logo',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(tr.text('logo_too_large')), findsOneWidget);
      expect(dialog, findsOneWidget);
      expect(store.runtime.profile.logoDataBase64, before.logoDataBase64);
      expect(store.runtime.profile.logoFileName, before.logoFileName);
      final profileAfter = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      expect(profileAfter.read<String>('value'), originalJson);
    },
  );
}
