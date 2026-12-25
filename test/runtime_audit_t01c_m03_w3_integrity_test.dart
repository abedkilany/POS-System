import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 diagnostics integrity action accepts a flushed audit record',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await AuditLogger.record(
        entityType: 'm03_fixture',
        entityId: 'm03-integrity-valid',
        action: 'integrity_fixture',
        summary: 'Valid audit integrity fixture',
      );
      await AuditLogger.flushPending();
      final stored = await fixture.database.customSelect(
        "SELECT id, record_hash, previous_hash FROM audit_logs "
        "WHERE entity_id = 'm03-integrity-valid'",
      ).getSingle();
      expect(stored.read<String>('id'), isNotEmpty);
      expect(stored.read<String>('record_hash'), isNotEmpty);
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
          tr.format('audit_integrity_ok', {'count': expectedCheckedRows}),
        ),
        findsOneWidget,
      );
    },
  );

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

  testWidgets(
    'M03 overlapping diagnostics integrity reads return the same chain result',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await AuditLogger.record(
        entityType: 'm03_fixture',
        entityId: 'm03-concurrent-integrity',
        action: 'integrity_fixture',
        summary: 'Concurrent audit integrity fixture',
      );
      await AuditLogger.flushPending();
      final before = await fixture.database.customSelect(
        'SELECT id, previous_hash, record_hash FROM audit_logs ORDER BY rowid',
      ).get();

      final results = await Future.wait<AuditIntegrityResult>([
        AuditLogger.verifyIntegrity(),
        AuditLogger.verifyIntegrity(),
      ]);

      expect(results, hasLength(2));
      expect(results.every((result) => result.ok), isTrue);
      expect(
        results.map((result) => result.checkedRows).toSet(),
        <int>{before.length},
      );
      final after = await fixture.database.customSelect(
        'SELECT id, previous_hash, record_hash FROM audit_logs ORDER BY rowid',
      ).get();
      expect(
        after.map((row) => row.data).toList(),
        before.map((row) => row.data).toList(),
      );
    },
  );
}
