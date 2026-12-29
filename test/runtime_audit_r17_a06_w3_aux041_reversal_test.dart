import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _setActor(M03Fixture fixture, Set<String> permissions) =>
    fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'r17-a06-w3-aux041-clear-actor',
        fullName: 'R17 clear logs actor',
        username: 'r17-a06-w3-clear-logs-actor',
        passwordHash: '',
        roleId: 'r17-a06-w3-clear-logs-role',
      ),
      currentRole: 'r17-a06-w3-clear-logs-role',
      permissions: permissions,
      rememberLogin: false,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'A06 W3 AUX-041 clearing important logs requires confirmation and preserves audit history',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);

      const ordinaryId = 'r17-a06-w3-aux041-ordinary';
      const importantId = 'r17-a06-w3-aux041-important';
      const auditEntityId = 'r17-a06-w3-aux041-clear-audit';
      for (final (id, important) in <(String, int)>[
        (ordinaryId, 0),
        (importantId, 1),
      ]) {
        await fixture.database.customStatement(
          '''
            INSERT INTO app_logs (
              id, created_at, level, area, action, message, is_important
            ) VALUES (?, ?, ?, ?, ?, ?, ?)
          ''',
          <Object?>[
            id,
            DateTime.now().toUtc().toIso8601String(),
            'warning',
            'maintenance',
            'clear_fixture',
            'R17 clear fixture',
            important,
          ],
        );
      }
      await AuditLogger.record(
        entityType: 'maintenance',
        entityId: auditEntityId,
        action: 'clear_fixture',
        summary: 'Append-only audit history must survive technical log clear',
        userId: 'r17-a06-w3-audit-seed',
        userName: 'R17 audit seed',
        sourceModule: 'maintenance',
      );

      Future<int> appLogCount(String id) async => (await fixture.database
          .customSelect(
            'SELECT COUNT(*) AS row_count FROM app_logs WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(id)],
          )
          .getSingle())
          .read<int>('row_count');

      Future<List<Map<String, Object?>>> readAuditHistory() async =>
          (await fixture.database.customSelect(
            '''
              SELECT id, action, summary, user_id, user_name, source_module,
                previous_hash, record_hash
              FROM audit_logs WHERE entity_id = ?
            ''',
            variables: <Variable<Object>>[
              const Variable<String>(auditEntityId),
            ],
          ).get())
              .map((row) => row.data)
              .toList(growable: false);

      final auditBefore = await readAuditHistory();
      expect(auditBefore, hasLength(1));

      await _setActor(fixture, {AppPermission.maintenanceView});
      await tester.pumpWidget(
        m03App(Scaffold(body: DiagnosticsPage(store: fixture.store))),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(DiagnosticsPage)));
      final clearButton = find.widgetWithText(
        OutlinedButton,
        tr.text('clear_all_technical_logs'),
      );
      expect(clearButton, findsOneWidget);
      expect(tester.widget<OutlinedButton>(clearButton).onPressed, isNull);
      expect(await appLogCount(ordinaryId), 1);
      expect(await appLogCount(importantId), 1);

      await _setActor(
        fixture,
        {AppPermission.maintenanceView, AppPermission.maintenanceManage},
      );
      await tester.pumpWidget(
        m03App(
          Scaffold(
            body: DiagnosticsPage(
              key: const ValueKey('r17-maintenance-clear-manager'),
              store: fixture.store,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(clearButton);
      expect(tester.widget<OutlinedButton>(clearButton).onPressed, isNotNull);

      await tester.tap(clearButton);
      await tester.pumpAndSettle();
      expect(find.text(tr.text('final_irreversible_warning')), findsOneWidget);
      expect(find.text(tr.text('clear_all_technical_logs')), findsWidgets);
      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
      await tester.pumpAndSettle();
      expect(await appLogCount(ordinaryId), 1);
      expect(await appLogCount(importantId), 1);
      expect(await readAuditHistory(), auditBefore);

      await tester.tap(clearButton);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('confirm')));
      await tester.pumpAndSettle();

      expect(await appLogCount(ordinaryId), 0);
      expect(await appLogCount(importantId), 0);
      expect(await readAuditHistory(), auditBefore);
      expect((await AuditLogger.verifyIntegrity()).ok, isTrue);
    },
  );
}
