import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _ReplayableAttachmentPicker extends FilePicker {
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
        name: 'same-intent.txt',
        size: 16,
        bytes: Uint8List.fromList('same intent bytes'.codeUnits),
      ),
    ]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reselecting the same assistant attachment keeps one draft chip',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final originalPicker = FilePicker.platform;
    final picker = _ReplayableAttachmentPicker();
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
    await tester.tap(attach);
    await tester.pumpAndSettle();

    expect(picker.requests, 2);
    expect(find.text('same-intent.txt'), findsOneWidget);
    expect(find.byType(InputChip), findsOneWidget);
    final conversations = await fixture.database.customSelect('''
      SELECT COUNT(*) AS row_count FROM assistant_conversations
    ''').getSingle();
    final turns = await fixture.database.customSelect('''
      SELECT COUNT(*) AS row_count FROM assistant_chat_turns
    ''').getSingle();
    expect(conversations.read<int>('row_count'), 0);
    expect(turns.read<int>('row_count'), 0);
  });
}
