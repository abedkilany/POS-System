import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_attachment_service.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';

class _SelectedFilePicker extends FilePicker {
  _SelectedFilePicker(this.result);

  final FilePickerResult? result;
  var pickRequestCount = 0;
  List<String>? lastAllowedExtensions;
  bool lastAllowMultiple = true;
  bool lastWithData = false;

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
    pickRequestCount += 1;
    lastAllowedExtensions = allowedExtensions;
    lastAllowMultiple = allowMultiple;
    lastWithData = withData;
    return result;
  }
}

FilePickerResult _file(String name, List<int> bytes, {int? size}) =>
    FilePickerResult(<PlatformFile>[
      PlatformFile(
        name: name,
        size: size ?? bytes.length,
        bytes: Uint8List.fromList(bytes),
      ),
    ]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('assistant attachment validation', () {
    late FilePicker originalPlatform;

    setUp(() {
      originalPlatform = FilePicker.platform;
    });

    tearDown(() {
      FilePicker.platform = originalPlatform;
    });

    test('accepts supported UTF-8 text and strips BOM and surrounding whitespace',
        () async {
      final bytes = <int>[
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode('  fixture sales notes\n'),
      ];
      final picker = _SelectedFilePicker(_file('notes.TXT', bytes));
      FilePicker.platform = picker;

      final attachment = await AssistantAttachmentService.pickTextFile();

      expect(picker.pickRequestCount, 1);
      expect(picker.lastAllowedExtensions, <String>['txt', 'csv', 'json', 'md']);
      expect(picker.lastAllowMultiple, isFalse);
      expect(picker.lastWithData, isTrue);
      expect(attachment?.name, 'notes.TXT');
      expect(attachment?.text, 'fixture sales notes');
    });

    test('rejects empty, unsupported, oversized and invalid UTF-8 selections',
        () async {
      final cancelledPicker = _SelectedFilePicker(null);
      FilePicker.platform = cancelledPicker;
      expect(await AssistantAttachmentService.pickTextFile(), isNull);

      for (final fixture in <({FilePickerResult result, String errorCode})>[
        (
          result: _file('report.pdf', utf8.encode('not text')),
          errorCode: 'assistant_attachment_unsupported',
        ),
        (
          result: _file('oversized.txt', const <int>[0x61], size: 512 * 1024 + 1),
          errorCode: 'assistant_attachment_too_large',
        ),
        (
          result: _file('invalid.txt', const <int>[0xC3, 0x28]),
          errorCode: 'assistant_attachment_invalid_text',
        ),
        (
          result: _file('empty.txt', utf8.encode('  \n  ')),
          errorCode: 'assistant_attachment_empty',
        ),
      ]) {
        FilePicker.platform = _SelectedFilePicker(fixture.result);
        await expectLater(
          AssistantAttachmentService.pickTextFile(),
          throwsA(isA<AssistantConversationException>().having(
            (error) => error.code,
            'code',
            fixture.errorCode,
          )),
        );
      }
    });
  });
}
