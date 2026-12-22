import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/sql_result_export_service.dart';

class _SavingFilePicker extends FilePicker {
  _SavingFilePicker(this.path);

  final String? path;
  String? requestedFileName;
  String? requestedDialogTitle;
  List<String>? requestedExtensions;
  Uint8List? pluginBytes;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    requestedFileName = fileName;
    requestedDialogTitle = dialogTitle;
    requestedExtensions = allowedExtensions;
    pluginBytes = bytes;
    return path;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('JSON SQL results are written to the selected isolated file', () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_export_');
    final output = File('${directory.path}/selected-report.json');
    final originalPlatform = FilePicker.platform;
    final picker = _SavingFilePicker(output.path);
    try {
      FilePicker.platform = picker;
      final rows = <Map<String, Object?>>[
        <String, Object?>{'id': 7, 'description': 'row, with "quotes"', 'note': null},
      ];
      await SqlResultExportService.exportRows(
        rows: rows,
        format: ' JSON ',
        baseFileName: 'isolated-report',
        dialogTitle: 'Save local SQL result',
      );

      expect(picker.requestedFileName, 'isolated-report.json');
      expect(picker.requestedDialogTitle, 'Save local SQL result');
      expect(picker.requestedExtensions, <String>['json']);
      expect(picker.pluginBytes, isNull);
      expect(await output.exists(), isTrue);
      expect(
        await output.readAsString(),
        const JsonEncoder.withIndent('  ').convert(rows),
      );
    } finally {
      FilePicker.platform = originalPlatform;
      await directory.delete(recursive: true);
    }
  });

  test('empty results and cancelled save do not create an export file', () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_export_cancel_');
    final originalPlatform = FilePicker.platform;
    final picker = _SavingFilePicker(null);
    try {
      FilePicker.platform = picker;
      await expectLater(
        SqlResultExportService.exportRows(
          rows: const <Map<String, Object?>>[],
          format: 'json',
          baseFileName: 'empty',
        ),
        throwsStateError,
      );
      expect(picker.requestedFileName, isNull);

      await expectLater(
        SqlResultExportService.exportRows(
          rows: const <Map<String, Object?>>[
            <String, Object?>{'value': 1},
          ],
          format: 'csv',
          baseFileName: 'cancelled',
        ),
        throwsStateError,
      );
      expect(picker.requestedFileName, 'cancelled.csv');
      expect(await File('${directory.path}/cancelled.csv').exists(), isFalse);
    } finally {
      FilePicker.platform = originalPlatform;
      await directory.delete(recursive: true);
    }
  });
}
