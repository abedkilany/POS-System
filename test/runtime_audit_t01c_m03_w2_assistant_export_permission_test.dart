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

class _RestrictedActorOutputPicker extends FilePicker {
  _RestrictedActorOutputPicker(this.path);

  final String path;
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

void main() {
  testWidgets(
    'AUX-050.permissions restricted actor can export a saved report',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const actorId = 'm03-assistant-export-restricted-actor';
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M03 restricted assistant exporter',
          username: actorId,
          passwordHash: '',
          roleId: actorId,
        ),
        currentRole: actorId,
        permissions: const <String>{},
        rememberLogin: false,
      );
      expect(fixture.store.security.canViewSales, isFalse);

      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'M03 saved report available to a restricted actor.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'Saved sales summary for permission boundary.',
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

      final directory = Directory.systemTemp.createTempSync(
        'm03-restricted-assistant-export-',
      );
      final output = File('${directory.path}/restricted-export.xlsx');
      final previousPicker = FilePicker.platform;
      final picker = _RestrictedActorOutputPicker(output.path);
      FilePicker.platform = picker;
      addTearDown(() {
        FilePicker.platform = previousPicker;
        directory.deleteSync(recursive: true);
      });

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await tester.tap(find.byTooltip(tr.text('assistant_history_title')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('M03 saved report available to a restricted actor.'),
      );
      await tester.pumpAndSettle();

      final exportButton =
          find.widgetWithText(TextButton, tr.text('assistant_export_excel'));
      expect(exportButton, findsOneWidget);
      expect(tester.widget<TextButton>(exportButton).onPressed, isNotNull);
      await tester.tap(exportButton);
      await tester.pumpAndSettle();

      expect(picker.saveRequestCount, 1);
      expect(output.existsSync(), isTrue);
      expect(output.lengthSync(), greaterThan(0));
    },
  );
}
