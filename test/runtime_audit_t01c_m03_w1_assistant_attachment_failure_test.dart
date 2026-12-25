import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _FailingAttachmentPicker extends FilePicker {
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
    throw PlatformException(code: 'picker_unavailable');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('failed attachment selection leaves no draft and allows retry',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final originalPicker = FilePicker.platform;
    final picker = _FailingAttachmentPicker();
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
    await tester.pumpAndSettle();

    expect(picker.requests, 1);
    expect(find.byType(InputChip), findsNothing);
    expect(tester.widget<IconButton>(attach).onPressed, isNotNull);
    await tester.tap(attach);
    await tester.pumpAndSettle();
    expect(picker.requests, 2);
    expect(find.byType(InputChip), findsNothing);
  });
}
