import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_report_export_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _M03ExcelPathPicker extends FilePicker {
  _M03ExcelPathPicker(this.path);

  final String path;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('assistant Excel report artifact survives fresh app store reopen',
      () async {
    final directory = await Directory.systemTemp.createTemp('m03-xlsx-reopen-');
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    final output = File('${directory.path}/assistant-report.xlsx');
    final previousPicker = FilePicker.platform;
    FilePicker.platform = _M03ExcelPathPicker(output.path);
    addTearDown(() => FilePicker.platform = previousPicker);
    var fixture = await M03Fixture.open(file: databaseFile);
    const turn = AssistantChatTurn.assistant(
      'Excel report survives app restart.',
      reports: <AssistantJsonMap>[
        <String, Object?>{
          'tool': 'sales_summary',
          'period': 'today',
          'baseCurrency': 'USD',
          'data': <String, Object?>{
            'totals': <String, Object?>{'gross': 310, 'count': 4},
          },
        },
      ],
    );
    await AssistantReportExportService.exportExcel(
      turn: turn,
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
    final beforeReopen = await output.readAsBytes();
    await fixture.close();
    fixture = await M03Fixture.open(file: databaseFile);
    addTearDown(fixture.close);

    expect(await output.exists(), isTrue);
    expect(await output.readAsBytes(), beforeReopen);
    expect(fixture.store.runtime.identity.deviceId, isNotEmpty);
  });
}
