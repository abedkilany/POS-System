import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_read_tool_service.dart';
import 'package:ventio/features/assistant/assistant_report_export_service.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sale_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _ExcelOutputPicker extends FilePicker {
  _ExcelOutputPicker(this.path);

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
  }) async =>
      path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AUX-050 Excel preserves a fixture-derived sales total', () async {
    final directory = Directory.systemTemp.createTempSync(
      'm03-assistant-excel-calculation-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    var fixture = await M03Fixture.open(file: databaseFile);
    addTearDown(() => fixture.close());
    const productId = 'm03-assistant-excel-calculation-product';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: 'M03 assistant calculation item',
        code: 'M03-ASSISTANT-CALC',
        price: 12,
        cost: 5,
        stock: 3,
        category: 'M03',
      ),
    );
    await fixture.store.commerce.createSale(
      customerName: 'M03 assistant calculation customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: productId,
          productName: 'M03 assistant calculation item',
          quantity: 2,
          unitPrice: 12,
        ),
      ],
    );
    final now = DateTime.now();
    String date(DateTime value) =>
        '${value.year.toString().padLeft(4, '0')}-'
        '${value.month.toString().padLeft(2, '0')}-'
        value.day.toString().padLeft(2, '0');
    final report = await AssistantReadToolService.execute(
      store: fixture.store,
      name: 'sales_summary',
      arguments: <String, Object?>{'from': date(now), 'to': date(now)},
    );
    final data = Map<String, Object?>.from(report['data'] as Map);
    final currencyRows = (data['grossBaseAmountsByCurrency'] as List)
        .cast<Map<String, Object?>>();
    expect(data['invoiceCount'], 1);
    expect(currencyRows.single['currency'], 'USD');
    expect(currencyRows.single['grossAmount'], 24);

    final output = File('${directory.path}/sales-summary.xlsx');
    final previousPicker = FilePicker.platform;
    FilePicker.platform = _ExcelOutputPicker(output.path);
    addTearDown(() => FilePicker.platform = previousPicker);
    await AssistantReportExportService.exportExcel(
      turn: AssistantChatTurn.assistant(
        'Fixture-derived sales summary.',
        reports: <AssistantJsonMap>[report],
      ),
      fileName: 'sales-summary',
      dialogTitle: 'Save M03 sales summary',
      summaryLabel: 'Summary',
      columnLabels: const <String, String>{
        'report': 'Report',
        'period': 'Period',
        'generatedAtUtc': 'Generated',
        'currency': 'Currency',
        'section': 'Section',
        'field': 'Field',
        'value': 'Value',
      },
      reportNames: const <String, String>{'sales_summary': 'Sales summary'},
    );

    expect(await output.exists(), isTrue);
    final archive = ZipDecoder().decodeBytes(await output.readAsBytes());
    final sheet = archive.findFile('xl/worksheets/sheet1.xml');
    expect(sheet, isNotNull);
    final xml = String.fromCharCodes(sheet!.content as List<int>);
    expect(xml, contains('<t>Sales summary</t>'));
    expect(xml, contains('<t>USD</t>'));
    expect(RegExp(r'<t>24(?:\.0)?</t>').hasMatch(xml), isTrue);
    await fixture.close();
    fixture = await M03Fixture.open(file: databaseFile);
    expect(await output.exists(), isTrue);
    final artifactAfterReopen = ZipDecoder().decodeBytes(
      await output.readAsBytes(),
    );
    expect(artifactAfterReopen.findFile('xl/worksheets/sheet1.xml'), isNotNull);
  });
}
