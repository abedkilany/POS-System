import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_report_export_service.dart';

class _OutputPathFilePicker extends FilePicker {
  _OutputPathFilePicker(this.path);

  final String? path;
  var saveRequestCount = 0;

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
    saveRequestCount += 1;
    return path;
  }
}

AssistantChatTurn _reportTurn() => const AssistantChatTurn.assistant(
      'Fixture report answer.',
      reports: <AssistantJsonMap>[
        <String, Object?>{
          'tool': 'sales_summary',
          'period': 'today',
          'generatedAtUtc': '2026-01-01T00:00:00Z',
          'baseCurrency': 'USD',
          'source': 'isolated_fixture',
          'data': <String, Object?>{
            'totals': <String, Object?>{'gross': 125, 'count': 3},
          },
        },
      ],
    );

Future<void> _exportPdf(AssistantChatTurn turn, String fileName) =>
    AssistantReportExportService.exportPdf(
      turn: turn,
      fileName: fileName,
      dialogTitle: 'Save isolated report',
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('assistant report export file boundary', () {
    late Directory directory;
    late File excelFile;
    late File pdfFile;
    late _OutputPathFilePicker picker;
    late FilePicker previousPicker;

    setUp(() async {
      previousPicker = FilePicker.platform;
      directory = await Directory.systemTemp.createTemp('t01c_w21_export_');
      excelFile = File('${directory.path}/assistant-report.xlsx');
      pdfFile = File('${directory.path}/assistant-report.pdf');
      picker = _OutputPathFilePicker(excelFile.path);
      FilePicker.platform = picker;
    });

    tearDown(() async {
      FilePicker.platform = previousPicker;
      await directory.delete(recursive: true);
    });

    test('Excel report export writes inspectable workbook content to the chosen temp path',
        () async {
      await AssistantReportExportService.exportExcel(
        turn: _reportTurn(),
        fileName: 'assistant-report',
        dialogTitle: 'Save isolated report',
        summaryLabel: 'Summary',
        columnLabels: const <String, String>{
          'report': 'Report',
          'period': 'Period',
          'generatedAtUtc': 'Generated',
          'currency': 'Currency',
          'source': 'Source',
          'section': 'Section',
          'field': 'Field',
          'value': 'Value',
        },
        reportNames: const <String, String>{'sales_summary': 'Sales summary'},
      );

      expect(picker.saveRequestCount, 1);
      expect(await excelFile.exists(), isTrue);
      final archive = ZipDecoder().decodeBytes(await excelFile.readAsBytes());
      final sheet = archive.findFile('xl/worksheets/sheet1.xml');
      expect(sheet, isNotNull);
      final xml = utf8.decode(sheet!.content as List<int>);
      expect(xml, contains('<t>Sales summary</t>'));
      expect(xml, contains('<t>today</t>'));
      expect(xml, contains('<t>totals</t>'));
      expect(xml, contains('<t>gross</t>'));
      expect(xml, contains('<t>125</t>'));
      expect(xml, contains('<t>3</t>'));
    });

    test('PDF report export writes a PDF file to the chosen temp path', () async {
      picker = _OutputPathFilePicker(pdfFile.path);
      FilePicker.platform = picker;

      await _exportPdf(_reportTurn(), 'assistant-report');

      expect(picker.saveRequestCount, 1);
      expect(await pdfFile.exists(), isTrue);
      final bytes = await pdfFile.readAsBytes();
      expect(bytes.length, greaterThan(1000));
      expect(utf8.decode(bytes.take(5).toList()), '%PDF-');
    });

    test('cancelling the PDF report export leaves no PDF artifact', () async {
      picker = _OutputPathFilePicker(null);
      FilePicker.platform = picker;

      await expectLater(
        _exportPdf(_reportTurn(), 'cancelled-report'),
        throwsA(isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('cancelled'),
        )),
      );
      expect(picker.saveRequestCount, 1);
      expect(await File('${directory.path}/cancelled-report.pdf').exists(),
          isFalse);
    });

    test('empty report and picker cancellation produce no output file', () async {
      await expectLater(
        AssistantReportExportService.exportExcel(
          turn: const AssistantChatTurn.assistant('No report data.'),
          fileName: 'empty-report',
          dialogTitle: 'Save isolated report',
          summaryLabel: 'Summary',
          columnLabels: const <String, String>{},
          reportNames: const <String, String>{},
        ),
        throwsStateError,
      );
      expect(picker.saveRequestCount, 0);
      expect(await excelFile.exists(), isFalse);

      picker = _OutputPathFilePicker(null);
      FilePicker.platform = picker;
      await expectLater(
        AssistantReportExportService.exportExcel(
          turn: _reportTurn(),
          fileName: 'cancelled-report',
          dialogTitle: 'Save isolated report',
          summaryLabel: 'Summary',
          columnLabels: const <String, String>{},
          reportNames: const <String, String>{'sales_summary': 'Sales'},
        ),
        throwsA(isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('cancelled'),
        )),
      );
      expect(picker.saveRequestCount, 1);
      expect(await File('${directory.path}/cancelled-report.xlsx').exists(),
          isFalse);
    });
  });
}
