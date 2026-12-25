import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _PendingAttachmentPicker extends FilePicker {
  final Completer<FilePickerResult?> result = Completer<FilePickerResult?>();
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
  }) {
    requests += 1;
    return result.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('assistant chat suppresses overlapping attachment picker requests',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final originalPicker = FilePicker.platform;
    final picker = _PendingAttachmentPicker();
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = originalPicker);
    m03UseWideView(tester);

    await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(AssistantChatPage)),
    );
    final attach = find.byTooltip(tr.text('assistant_attach_file'));
    await tester.tap(attach);
    await tester.pump();

    expect(picker.requests, 1);
    expect(tester.widget<IconButton>(attach).onPressed, isNull);
    await tester.tap(attach);
    await tester.pump();
    expect(picker.requests, 1);

    picker.result.complete(FilePickerResult(<PlatformFile>[
      PlatformFile(
        name: 'one-selected-file.txt',
        size: 15,
        bytes: Uint8List.fromList('one selected file'.codeUnits),
      ),
    ]));
    await tester.pumpAndSettle();
    expect(find.text('one-selected-file.txt'), findsOneWidget);
    expect(picker.requests, 1);
  });
}
