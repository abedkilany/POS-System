import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _M03PermissionGapPicker extends FilePicker {
  _M03PermissionGapPicker(this.path);

  final String path;
  var requests = 0;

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
    requests += 1;
    if (bytes != null) await File(path).writeAsBytes(bytes);
    return path;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('assistant PDF export proceeds without reportsExport permission',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp('m03-export-gap-');
    addTearDown(() => directory.delete(recursive: true));
    final output = File('${directory.path}/assistant-report.pdf');
    final fixture = await m03OpenWidgetFixture(tester);
    m03UseWideView(tester);
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w1-no-report-export',
        fullName: 'M03 actor without export permission',
        username: 'm03-no-report-export',
        passwordHash: '',
        roleId: 'm03-w1-no-report-export',
      ),
      currentRole: 'm03-w1-no-report-export',
      permissions: const <String>{},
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
      assistantContent: 'The report is ready.',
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
    final picker = _M03PermissionGapPicker(output.path);
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previousPicker);

    await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(AssistantChatPage)));
    expect(
      fixture.store.security.hasPermission(AppPermission.reportsExport),
      isFalse,
    );
    await tester.tap(find.text(tr.text('assistant_export_pdf')));
    await tester.pumpAndSettle();

    expect(picker.requests, 1);
    expect(await output.exists(), isTrue);
    expect(String.fromCharCodes((await output.readAsBytes()).take(5)), '%PDF-');
  });
}
