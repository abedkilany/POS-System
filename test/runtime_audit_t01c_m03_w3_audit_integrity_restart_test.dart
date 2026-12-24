import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 audit integrity action finds persisted corruption after database reopen',
    (tester) async {
      m03UseWideView(tester);
      final root = Directory.systemTemp.createTempSync('m03-audit-restart-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile = File('${root.path}${Platform.pathSeparator}store.sqlite');
      final original = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      await original.database.customStatement(
        'INSERT INTO audit_logs '
        '(id, created_at, entity_type, entity_id, action, summary, details, '
        'previous_hash, record_hash, hash_version) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'm03-restart-invalid-audit',
          '2026-02-01T00:00:00.000Z',
          'm03_fixture',
          'm03-restart-invalid-audit',
          'fixture',
          'Persisted deliberately invalid audit record',
          '',
          '',
          'known-invalid-restart-hash',
          1,
        ],
      );
      final expectedCheckedRows = (await original.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM audit_logs',
      ).getSingle()).read<int>('row_count');

      await original.store.runtime.prepareForShutdown();
      await LocalDatabaseService.resetForTesting();
      final reopened = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      await tester.pumpWidget(m03App(DiagnosticsPage(store: reopened.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(DiagnosticsPage)),
      );
      await tester.tap(
        find.widgetWithText(
          OutlinedButton,
          tr.text('verify_audit_integrity'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          tr.format('audit_integrity_failed', {
            'count': expectedCheckedRows,
            'id': 'm03-restart-invalid-audit',
          }),
        ),
        findsOneWidget,
      );
    },
  );
}
