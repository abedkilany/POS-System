import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _RestrictedActorFilePicker extends FilePicker {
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
    return FilePickerResult(<PlatformFile>[
      PlatformFile(
        name: 'restricted-actor-notes.txt',
        size: 20,
        bytes: Uint8List.fromList('isolated local notes'.codeUnits),
      ),
    ]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'authenticated actor without report permissions can attach a local text file to assistant chat',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w1-assistant-attachment-restricted',
          fullName: 'M03 assistant attachment restricted actor',
          username: 'm03-assistant-attachment-restricted',
          passwordHash: '',
          roleId: 'm03-assistant-attachment-restricted',
        ),
        currentRole: 'm03-assistant-attachment-restricted',
        permissions: const <String>{},
        rememberLogin: false,
      );
      expect(fixture.store.security.canViewSales, isFalse);
      expect(fixture.store.security.canViewInventory, isFalse);
      final originalPicker = FilePicker.platform;
      final picker = _RestrictedActorFilePicker();
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = originalPicker);
      m03UseWideView(tester);

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await tester.tap(find.byTooltip(tr.text('assistant_attach_file')));
      await tester.pumpAndSettle();

      expect(picker.requests, 1);
      expect(find.text('restricted-actor-notes.txt'), findsOneWidget);
      expect(fixture.store.security.canViewSales, isFalse);
      expect(fixture.store.security.canViewInventory, isFalse);
    },
  );
}
