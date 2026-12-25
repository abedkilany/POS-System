import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 cleanup leaves audit history and accepts a later technical event',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final oldTime = DateTime.now().toUtc().subtract(const Duration(days: 30));
      await fixture.database.customStatement(
        'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          'm03-cleanup-reversal-old',
          oldTime.toIso8601String(),
          'info',
          'maintenance',
          'retention',
          'old technical record',
          0,
        ],
      );
      await AuditLogger.record(
        entityType: 'product',
        entityId: 'm03-cleanup-reversal-audit',
        action: 'm03_change',
        summary: 'business audit retained through cleanup',
      );

      m03UseWideView(tester);
      await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(DiagnosticsPage)));
      await tester.tap(
        find.widgetWithText(
          OutlinedButton,
          tr.text('delete_old_non_important_logs'),
        ),
      );
      await tester.pumpAndSettle();

      final oldRows = await fixture.database.customSelect(
        "SELECT id FROM app_logs WHERE id = 'm03-cleanup-reversal-old'",
      ).get();
      expect(oldRows, isEmpty);

      await tester.runAsync(
        () => AppLogger.info(
          area: 'maintenance',
          action: 'post_cleanup',
          message: 'technical logging remains available after cleanup',
        ),
      );
      final newRows = await fixture.database.customSelect(
        "SELECT message FROM app_logs WHERE action = 'post_cleanup'",
      ).get();
      final auditRows = await fixture.database.customSelect(
        "SELECT summary FROM audit_logs WHERE entity_id = 'm03-cleanup-reversal-audit'",
      ).get();
      expect(newRows.map((row) => row.read<String>('message')), [
        'technical logging remains available after cleanup',
      ]);
      expect(auditRows.map((row) => row.read<String>('summary')), [
        'business audit retained through cleanup',
      ]);
    },
  );
}
