import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/models/app_user.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  for (final grants in <Set<String>>[
    <String>{}, <String>{'reports.export'}, <String>{'sales.view'},
    <String>{'reports.export', 'sales.view'},
  ]) {
  testWidgets(
    'AUX-050.permissions saved sales export requires both grants $grants',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const actorId = 'r12-a06-w3-assistant-export-restricted';
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'R12 restricted assistant exporter',
          username: actorId,
          passwordHash: '',
          roleId: actorId,
        ),
        currentRole: actorId,
        permissions: grants,
        rememberLogin: false,
      );
      expect(fixture.store.security.canViewSales, grants.contains('sales.view'));
      expect(fixture.store.security.hasPermission('reports.export'), grants.contains('reports.export'));

      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'R12 saved report available to a restricted actor.',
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

      final allowed = grants.containsAll({'reports.export', 'sales.view'});
      final directory = Directory.systemTemp.createTempSync('r14-aux050-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final output = File('${directory.path}/report.xlsx');
      final picker = M03SavePicker(output.path);
      m03UsePicker(picker);
      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await tester.tap(find.byTooltip(tr.text('assistant_history_title')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('R12 saved report available to a restricted actor.'),
      );
      await tester.pumpAndSettle();

      final exportButton =
          find.widgetWithText(TextButton, tr.text('assistant_export_excel'));
      final pdfButton = find.widgetWithText(TextButton, tr.text('assistant_export_pdf'));
      if (!allowed) {
        expect(exportButton, findsNothing);
        expect(pdfButton, findsNothing);
        expect(picker.requests, isEmpty);
        expect(output.existsSync(), isFalse);
      } else {
        expect(exportButton, findsOneWidget);
        await tester.tap(exportButton);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final timer = Stopwatch()..start();
          while (timer.elapsed < const Duration(seconds: 5)) {
            if (output.existsSync() && output.lengthSync() > 100) break;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        expect(picker.requests, hasLength(1));
        expect(output.existsSync(), isTrue);
        final bytes = output.readAsBytesSync();
        expect(bytes.length, greaterThan(100));
        expect(bytes.take(4), [0x50, 0x4b, 0x03, 0x04]);
      }
    },
  );
  }
}
