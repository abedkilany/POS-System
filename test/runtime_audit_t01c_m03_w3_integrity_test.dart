import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 diagnostics integrity action reports a known invalid stored record',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await AuditLogger.flushPending();
      await fixture.database.customStatement(
        'INSERT INTO audit_logs '
        '(id, created_at, entity_type, entity_id, action, summary, details, '
        'previous_hash, record_hash, hash_version) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'm03-integrity-invalid',
          '2026-02-01T00:00:00.000Z',
          'm03_fixture',
          'm03-integrity-invalid',
          'fixture',
          'Deliberately invalid integrity fixture',
          '',
          '',
          'known-invalid-fixture-hash',
          1,
        ],
      );
      final expectedCheckedRows = (await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM audit_logs',
      ).getSingle()).read<int>('row_count');

      await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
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
            'id': 'm03-integrity-invalid',
          }),
        ),
        findsOneWidget,
      );
    },
  );
}
