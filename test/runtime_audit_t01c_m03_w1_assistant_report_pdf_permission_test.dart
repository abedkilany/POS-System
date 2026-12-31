import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _M03ReportPdfPicker extends FilePicker {
  _M03ReportPdfPicker(this.path);

  final String path;
  final requests = <String>[];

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
    requests.add(fileName ?? '');
    return path;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reportsExport actor can export an assistant PDF report',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp('m03-report-perm-');
    addTearDown(() => directory.delete(recursive: true));
    final output = File('${directory.path}/assistant-report.pdf');
    final fixture = await m03OpenWidgetFixture(tester);
    m03UseWideView(tester);
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w1-report-export-actor',
        fullName: 'M03 report export actor',
        username: 'm03-report-export-actor',
        passwordHash: '',
        roleId: 'm03-report-export-actor',
      ),
      currentRole: 'm03-report-export-actor',
      permissions: const <String>{AppPermission.reportsExport},
      rememberLogin: false,
    );
    final history = AssistantChatHistoryStore();
    final pending = await history.beginExchange(
      fixture.store,
      userContent: 'Show the isolated report.',
    );
    await history.completeExchange(
      fixture.store,
      exchangeId: pending.exchangeId,
      assistantContent: 'Three rows were found.',
      reports: const <AssistantJsonMap>[
        <String, Object?>{
          'tool': 'sales_summary',
          'period': 'today',
          'baseCurrency': 'USD',
          'data': <String, Object?>{'count': 3},
        },
      ],
    );
    final previousPicker = FilePicker.platform;
    final picker = _M03ReportPdfPicker(output.path);
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previousPicker);

    await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(AssistantChatPage)));
    expect(find.text(tr.text('assistant_export_pdf')), findsOneWidget);
    await tester.tap(find.text(tr.text('assistant_export_pdf')));
    await tester.pumpAndSettle();

    expect(fixture.store.security.hasPermission(AppPermission.reportsExport), isTrue);
    expect(picker.requests, hasLength(1));
    expect(await output.exists(), isTrue);
    expect(String.fromCharCodes((await output.readAsBytes()).take(5)), '%PDF-');
  });

  testWidgets('reportsExport actor receives exact assistant Excel report totals',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp('m03-report-xlsx-');
    addTearDown(() => directory.delete(recursive: true));
    final output = File('${directory.path}/assistant-report.xlsx');
    final fixture = await m03OpenWidgetFixture(tester);
    m03UseWideView(tester);
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w1-report-excel-actor',
        fullName: 'M03 report Excel actor',
        username: 'm03-report-excel-actor',
        passwordHash: '',
        roleId: 'm03-report-excel-actor',
      ),
      currentRole: 'm03-report-excel-actor',
      permissions: const <String>{AppPermission.reportsExport},
      rememberLogin: false,
    );
    final history = AssistantChatHistoryStore();
    final pending = await history.beginExchange(
      fixture.store,
      userContent: 'Export the isolated totals.',
    );
    await history.completeExchange(
      fixture.store,
      exchangeId: pending.exchangeId,
      assistantContent: 'Gross sales are 125 across three records.',
      reports: const <AssistantJsonMap>[
        <String, Object?>{
          'tool': 'sales_summary',
          'period': 'today',
          'generatedAtUtc': '2026-01-01T00:00:00Z',
          'baseCurrency': 'USD',
          'data': <String, Object?>{
            'totals': <String, Object?>{'gross': 125, 'count': 3},
          },
        },
      ],
    );
    final previousPicker = FilePicker.platform;
    final picker = _M03ReportPdfPicker(output.path);
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previousPicker);

    await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(AssistantChatPage)));
    await tester.tap(find.text(tr.text('assistant_export_excel')));
    await tester.pumpAndSettle();

    expect(fixture.store.security.hasPermission(AppPermission.reportsExport), isTrue);
    expect(picker.requests, hasLength(1));
    final workbook = ZipDecoder().decodeBytes(await output.readAsBytes());
    final sheet = workbook.findFile('xl/worksheets/sheet1.xml');
    expect(sheet, isNotNull);
    final xml = utf8.decode(sheet!.content as List<int>);
    expect(xml, contains('Sales summary'));
    expect(xml, contains('gross'));
    expect(xml, contains('125'));
    expect(xml, contains('count'));
    expect(xml, contains('3'));
  });
}
