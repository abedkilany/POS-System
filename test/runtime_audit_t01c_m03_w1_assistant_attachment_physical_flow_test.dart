import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _AttachmentFlowPicker extends FilePicker {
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
      FilePickerResult(<PlatformFile>[
        PlatformFile(
          name: 'm03-attachment-flow.txt',
          size: 26,
          bytes: Uint8List.fromList(
            utf8.encode('M03_ATTACHMENT_SECRET_CONTENT'),
          ),
        ),
      ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'assistant sends attached file bytes while history stores only its name and user question',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        apiKey: 'm03-attachment-flow-key',
      );
      await AssistantProviderSettingsService.saveSelectedModel(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        model: 'gemini-2.5-flash',
      );
      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        granted: true,
      );
      final originalPicker = FilePicker.platform;
      FilePicker.platform = _AttachmentFlowPicker();
      addTearDown(() => FilePicker.platform = originalPicker);
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, Object?>{
            'status': 'completed',
            'steps': <Object?>[
              <String, Object?>{'type': 'text', 'text': 'Fixture response.'},
            ],
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });

      m03UseWideView(tester);
      await http.runWithClient(() async {
        await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(
          tester.element(find.byType(AssistantChatPage)),
        );
        await tester.tap(find.byTooltip(tr.text('assistant_attach_file')));
        await tester.pumpAndSettle();
        expect(find.text('m03-attachment-flow.txt'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'Summarize these notes.');
        await tester.tap(find.byTooltip(tr.text('assistant_send')));
        await tester.pumpAndSettle();

        expect(requests, hasLength(1));
        expect(requests.single.url.path, '/v1beta/interactions');
        expect(requests.single.body, contains('M03_ATTACHMENT_SECRET_CONTENT'));
        final turnRows = await fixture.database.customSelect('''
          SELECT user_content, attachment_name, assistant_content
          FROM assistant_chat_turns
        ''').get();
        expect(turnRows, hasLength(1));
        expect(turnRows.single.read<String>('user_content'), 'Summarize these notes.');
        expect(
          turnRows.single.read<String>('attachment_name'),
          'm03-attachment-flow.txt',
        );
        expect(
          turnRows.single.read<String>('assistant_content'),
          'Fixture response.',
        );
        expect(
          turnRows.single.read<String>('user_content'),
          isNot(contains('M03_ATTACHMENT_SECRET_CONTENT')),
        );
        expect(
          turnRows.single.read<String>('attachment_name'),
          isNot(contains('M03_ATTACHMENT_SECRET_CONTENT')),
        );
      }, () => client);
    },
  );
}
