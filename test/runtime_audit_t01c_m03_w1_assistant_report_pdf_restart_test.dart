import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_report_export_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _M03PdfPathPicker extends FilePicker {
  _M03PdfPathPicker(this.path);

  final String path;
  var saveRequests = 0;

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
    saveRequests += 1;
    return path;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('assistant PDF report artifact survives a fresh app store reopen',
      () async {
    final directory = await Directory.systemTemp.createTemp('m03-report-reopen-');
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    final pdfFile = File('${directory.path}/assistant-report.pdf');
    final previousPicker = FilePicker.platform;
    final picker = _M03PdfPathPicker(pdfFile.path);
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previousPicker);

    var fixture = await M03Fixture.open(file: databaseFile);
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
      fileName: 'assistant-report',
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
    final beforeReopen = await pdfFile.readAsBytes();
    expect(picker.saveRequests, 1);
    expect(String.fromCharCodes(beforeReopen.take(5)), '%PDF-');

    await fixture.close();
    fixture = await M03Fixture.open(file: databaseFile);
    addTearDown(fixture.close);
    final afterReopen = await pdfFile.readAsBytes();
    expect(afterReopen, beforeReopen);
    expect(fixture.store.runtime.identity.deviceId, isNotEmpty);
  });
}
