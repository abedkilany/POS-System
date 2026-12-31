import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/models/app_user.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _M03AssistantPdfRestartPicker extends FilePicker {
  _M03AssistantPdfRestartPicker(this.path);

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
  }) async {
    return path;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('assistant PDF artifact remains readable after store restart',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp('m03-pdf-restart-');
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    final output = File('${directory.path}/assistant-restart-report.pdf');
    final fixture = await m03OpenWidgetFixture(tester);
    m03UseWideView(tester);
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w1-pdf-restart-actor',
        fullName: 'M03 PDF restart actor',
        username: 'm03-pdf-restart-actor',
        passwordHash: '',
        roleId: 'm03-pdf-restart-actor',
      ),
      currentRole: 'm03-pdf-restart-actor',
      permissions: const <String>{AppPermission.reportsExport},
      rememberLogin: false,
    );
    final history = AssistantChatHistoryStore();
    final pending = await history.beginExchange(
      fixture.store,
      userContent: 'Export a report before reopening the store.',
    );
    await history.completeExchange(
      fixture.store,
      exchangeId: pending.exchangeId,
      assistantContent: 'The report contains three sales rows.',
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
    FilePicker.platform = _M03AssistantPdfRestartPicker(output.path);
    addTearDown(() => FilePicker.platform = previousPicker);

    await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(AssistantChatPage)),
    );
    await tester.tap(find.text(tr.text('assistant_export_pdf')));
    await tester.pumpAndSettle();
    expect(await output.exists(), isTrue);
    final beforeRestart = await output.readAsBytes();
    expect(String.fromCharCodes(beforeRestart.take(5)), '%PDF-');

    await tester.pumpWidget(m03App(const SizedBox.shrink()));
    await tester.pumpAndSettle();
    await fixture.close();
    final reopened = await M03Fixture.open();
    addTearDown(reopened.close);
    final afterRestart = await output.readAsBytes();
    expect(afterRestart, beforeRestart);
    expect(String.fromCharCodes(afterRestart.take(5)), '%PDF-');
  });
}
