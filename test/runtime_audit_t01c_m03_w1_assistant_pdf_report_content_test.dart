import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_report_export_service.dart';

class _PdfOutputPathPicker extends FilePicker {
  _PdfOutputPathPicker(this.path);

  final String path;
  final requestedNames = <String?>[];
  final requestedExtensions = <List<String>?>[];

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
    requestedNames.add(fileName);
    requestedExtensions.add(allowedExtensions);
    return path;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('assistant PDF export writes a PDF to the selected report file',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_m03_w1_pdf_');
    final path = '${directory.path}/sales-summary.pdf';
    final oldPicker = FilePicker.platform;
    final picker = _PdfOutputPathPicker(path);
    FilePicker.platform = picker;
    try {
      const turn = AssistantChatTurn.assistant(
        'Fixture report answer.',
        reports: <AssistantJsonMap>[
          <String, Object?>{
            'tool': 'sales_summary',
            'period': 'today',
            'baseCurrency': 'USD',
            'data': <String, Object?>{
              'totals': <String, Object?>{'gross': 125, 'count': 3},
            },
          },
        ],
      );

      await AssistantReportExportService.exportPdf(
        turn: turn,
        fileName: 'sales-summary',
        dialogTitle: 'Save fixture report',
        answerTitle: 'Answer',
        reportTitle: 'Report data',
        tableHeaders: const <String>['Section', 'Field', 'Value'],
        summaryLabel: 'Summary',
        reportLabel: 'Report',
        periodLabel: 'Period',
        currencyLabel: 'Currency',
        reportNames: const <String, String>{'sales_summary': 'Sales summary'},
        rightToLeft: false,
      );

      final output = File(path);
      expect(picker.requestedNames, ['sales-summary.pdf']);
      expect(picker.requestedExtensions, [['pdf']]);
      expect(await output.exists(), isTrue);
      final bytes = await output.readAsBytes();
      expect(bytes.length, greaterThan(1000));
      final pdf = latin1.decode(bytes);
      expect(pdf, startsWith('%PDF-'));
      expect(pdf.trimRight(), endsWith('%%EOF'));
    } finally {
      FilePicker.platform = oldPicker;
      await directory.delete(recursive: true);
    }
  });
}
