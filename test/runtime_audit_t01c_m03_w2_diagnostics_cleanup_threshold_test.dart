import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 diagnostics cleanup removes only non-important logs beyond retention',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final now = DateTime.now().toUtc();
      final olderThanRetention =
          now.subtract(const Duration(days: 14, minutes: 1));
      final insideRetention =
          now.subtract(const Duration(days: 14)).add(const Duration(minutes: 1));
      await fixture.database.customStatement(
        'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          'm03-w2-cleanup-expired',
          olderThanRetention.toIso8601String(),
          'warning',
          'maintenance',
          'm03',
          'expired unimportant row',
          0,
        ],
      );
      await fixture.database.customStatement(
        'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          'm03-w2-cleanup-recent',
          insideRetention.toIso8601String(),
          'warning',
          'maintenance',
          'm03',
          'recent unimportant row',
          0,
        ],
      );
      await fixture.database.customStatement(
        'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          'm03-w2-cleanup-important',
          olderThanRetention.toIso8601String(),
          'warning',
          'maintenance',
          'm03',
          'expired important row',
          1,
        ],
      );

      m03UseWideView(tester);
      await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(DiagnosticsPage)),
      );
      await tester.tap(
        find.widgetWithText(
          OutlinedButton,
          tr.text('delete_old_non_important_logs'),
        ),
      );
      await tester.pumpAndSettle();

      final rows = await fixture.database.customSelect(
        "SELECT id FROM app_logs WHERE id LIKE 'm03-w2-cleanup-%' ORDER BY id",
      ).get();
      expect(
        rows.map((row) => row.read<String>('id')).toList(),
        <String>['m03-w2-cleanup-important', 'm03-w2-cleanup-recent'],
      );
    },
  );
}
