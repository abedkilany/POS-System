import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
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
}
