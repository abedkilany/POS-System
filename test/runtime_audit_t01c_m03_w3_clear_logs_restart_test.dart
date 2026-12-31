import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 cleared technical log stays absent after reopening the database',
    (tester) async {
      m03UseWideView(tester);
      final root = Directory.systemTemp.createTempSync('m03-clear-restart-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile = File('${root.path}${Platform.pathSeparator}store.sqlite');
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      await fixture.database.customStatement(
        'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          'm03-restart-cleared-technical',
          '2026-02-01T00:00:00.000Z',
          'warning',
          'maintenance',
          'fixture',
          'Must remain deleted after reopen',
          0,
        ],
      );
      await AuditLogger.record(
        entityType: 'm03_fixture',
        entityId: 'm03-clear-restart-audit',
        action: 'fixture',
        summary: 'Audit history must survive technical log clear',
      );
      await AuditLogger.flushPending();

      await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(DiagnosticsPage)),
      );
      await tester.tap(
        find.widgetWithText(
          OutlinedButton,
          tr.text('clear_all_technical_logs'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        await fixture.database.customSelect(
          "SELECT id FROM app_logs WHERE id = 'm03-restart-cleared-technical'",
        ).get(),
        isEmpty,
      );

      await fixture.store.runtime.prepareForShutdown();
      await LocalDatabaseService.resetForTesting();
      final reopened = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      final deletedAfterReopen = await reopened.database.customSelect(
        "SELECT id FROM app_logs WHERE id = 'm03-restart-cleared-technical'",
      ).get();
      final retainedAudit = await reopened.database.customSelect(
        "SELECT entity_id, summary FROM audit_logs "
        "WHERE entity_id = 'm03-clear-restart-audit'",
      ).getSingle();

      expect(deletedAfterReopen, isEmpty);
      expect(retainedAudit.read<String>('entity_id'), 'm03-clear-restart-audit');
      expect(
        retainedAudit.read<String>('summary'),
        'Audit history must survive technical log clear',
      );
    },
  );
}
