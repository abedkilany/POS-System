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
        id: 'r12-aux040-cleanup-actor',
        fullName: 'R12 cleanup actor',
        username: 'r12-cleanup-actor',
        passwordHash: '',
        roleId: 'r12-cleanup-role',
      ),
      currentRole: 'r12-cleanup-role',
      permissions: permissions,
      rememberLogin: false,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R12-A06-W1 AUX-040 authorized retention cleanup keeps important and audit history',
    (tester) async {
      // This witness covers D08 authorization and retention safeguards only.
      // Deleted old ordinary logs are not restored; the destructive recovery
      // policy remains blocked by the prior M03 R4 contract.
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);

      const oldOrdinaryId = 'r12-aux040-old-ordinary';
      const oldImportantId = 'r12-aux040-old-important';
      const recentOrdinaryId = 'r12-aux040-recent-ordinary';
      const auditEntityId = 'r12-aux040-retention-audit';
      final oldCreatedAt = DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 21))
          .toIso8601String();
      final recentCreatedAt = DateTime.now().toUtc().toIso8601String();
      for (final (id, createdAt, important) in <(String, String, int)>[
        (oldOrdinaryId, oldCreatedAt, 0),
        (oldImportantId, oldCreatedAt, 1),
        (recentOrdinaryId, recentCreatedAt, 0),
      ]) {
        await fixture.database.customStatement(
          '''
            INSERT INTO app_logs (
              id, created_at, level, area, action, message, is_important
            ) VALUES (?, ?, ?, ?, ?, ?, ?)
          ''',
          <Object?>[
            id,
            createdAt,
            'warning',
            'maintenance',
            'retention_fixture',
            'R12 retention fixture',
            important,
          ],
        );
      }
      await AuditLogger.record(
        entityType: 'maintenance',
        entityId: auditEntityId,
        action: 'retention_fixture',
        summary: 'Audit history must survive technical log retention cleanup',
        userId: 'r12-audit-seed',
        userName: 'R12 audit seed',
        sourceModule: 'maintenance',
      );

      Future<int> logCount(String id) async => (await fixture.database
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
      final cleanupButton = find.widgetWithText(
        OutlinedButton,
        tr.text('delete_old_non_important_logs'),
      );
      expect(cleanupButton, findsOneWidget);
      expect(tester.widget<OutlinedButton>(cleanupButton).onPressed, isNull);
      expect(await logCount(oldOrdinaryId), 1);
      expect(await logCount(oldImportantId), 1);
      expect(await logCount(recentOrdinaryId), 1);

      await _setActor(
        fixture,
        {AppPermission.maintenanceView, AppPermission.maintenanceManage},
      );
      await tester.pumpWidget(
        m03App(
          Scaffold(
            body: DiagnosticsPage(
              key: const ValueKey('r12-maintenance-manager'),
              store: fixture.store,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(cleanupButton);
      expect(tester.widget<OutlinedButton>(cleanupButton).onPressed, isNotNull);
      await tester.tap(cleanupButton);
      await tester.pumpAndSettle();

      expect(await logCount(oldOrdinaryId), 0);
      expect(await logCount(oldImportantId), 1);
      expect(await logCount(recentOrdinaryId), 1);
      expect(await readAuditHistory(), auditBefore);
      expect((await AuditLogger.verifyIntegrity()).ok, isTrue);
    },
  );
}
