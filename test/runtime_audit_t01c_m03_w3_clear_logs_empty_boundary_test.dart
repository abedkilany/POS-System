import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 clearing an empty technical log set preserves audit history',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await AuditLogger.record(
        entityType: 'm03_fixture',
        entityId: 'm03-empty-clear-audit',
        action: 'fixture',
        summary: 'Audit row survives empty technical clear',
      );
      await AuditLogger.flushPending();
      await AppLogger.deleteAll(includeImportant: true);

      final before = await AppLogger.counts();
      expect(before['appLogs'], 0);
      expect(before['auditLogs'], greaterThan(0));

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

      final after = await AppLogger.counts();
      final retainedAudit = await fixture.database.customSelect(
        "SELECT entity_id, summary FROM audit_logs "
        "WHERE entity_id = 'm03-empty-clear-audit'",
      ).getSingle();
      expect(after['appLogs'], 0);
      expect(after['auditLogs'], before['auditLogs']);
      expect(retainedAudit.read<String>('entity_id'), 'm03-empty-clear-audit');
      expect(
        retainedAudit.read<String>('summary'),
        'Audit row survives empty technical clear',
      );
    },
  );
}
