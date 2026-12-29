import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _setMaintenanceActor(M03Fixture fixture) =>
    fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'r17-aux040-cleanup-actor',
        fullName: 'R17 cleanup actor',
        username: 'r17-cleanup-actor',
        passwordHash: '',
        roleId: 'r17-cleanup-role',
      ),
      currentRole: 'r17-cleanup-role',
      permissions: {AppPermission.maintenanceView, AppPermission.maintenanceManage},
      rememberLogin: false,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A06-W2 AUX-040 old-log cleanup persists only the retention deletion after reopen',
    (tester) async {
      m03UseWideView(tester);
      final directory = await Directory.systemTemp.createTemp('r17-a06-aux040-');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final file = File('${directory.path}/logs.sqlite');
      var fixture = await tester.runAsync(() => M03Fixture.open(file: file));
      expect(fixture, isNotNull);
      var activeFixture = fixture!;
      await tester.runAsync(() => _setMaintenanceActor(activeFixture));

      const oldOrdinaryId = 'r17-aux040-old-ordinary';
      const oldImportantId = 'r17-aux040-old-important';
      const recentOrdinaryId = 'r17-aux040-recent-ordinary';
      const auditEntityId = 'r17-aux040-retention-audit';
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
        await activeFixture.database.customStatement(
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
            'r17_retention_fixture',
            'R17 retention fixture',
            important,
          ],
        );
      }
      await AuditLogger.record(
        entityType: 'maintenance',
        entityId: auditEntityId,
        action: 'retention_fixture',
        summary: 'Audit history remains outside technical log cleanup',
        userId: 'r17-audit-seed',
        userName: 'R17 audit seed',
        sourceModule: 'maintenance',
      );

      Future<int> logCount(String id) async => (await activeFixture.database
          .customSelect(
            'SELECT COUNT(*) AS row_count FROM app_logs WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(id)],
          )
          .getSingle())
          .read<int>('row_count');

      Future<List<Map<String, Object?>>> readAuditHistory() async =>
          (await activeFixture.database.customSelect(
            '''
              SELECT id, action, summary, user_id, user_name, source_module,
                previous_hash, record_hash
              FROM audit_logs WHERE entity_id = ?
            ''',
            variables: <Variable<Object>>[Variable<String>(auditEntityId)],
          ).get())
              .map((row) => row.data)
              .toList(growable: false);

      final auditBefore = await readAuditHistory();
      expect(auditBefore, hasLength(1));
      await tester.pumpWidget(
        m03App(Scaffold(body: DiagnosticsPage(store: activeFixture.store))),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(DiagnosticsPage)));
      final cleanupButton = find.widgetWithText(
        OutlinedButton,
        tr.text('delete_old_non_important_logs'),
      );
      expect(cleanupButton, findsOneWidget);
      await tester.ensureVisible(cleanupButton);
      await tester.tap(cleanupButton);
      await tester.pumpAndSettle();

      expect(await logCount(oldOrdinaryId), 0);
      expect(await logCount(oldImportantId), 1);
      expect(await logCount(recentOrdinaryId), 1);
      expect(await readAuditHistory(), auditBefore);
      expect((await AuditLogger.verifyIntegrity()).ok, isTrue);

      await activeFixture.close();
      fixture = await tester.runAsync(() => M03Fixture.open(file: file));
      expect(fixture, isNotNull);
      activeFixture = fixture!;
      expect(await logCount(oldOrdinaryId), 0);
      expect(await logCount(oldImportantId), 1);
      expect(await logCount(recentOrdinaryId), 1);
      expect(await readAuditHistory(), auditBefore);
      expect((await AuditLogger.verifyIntegrity()).ok, isTrue);
      await activeFixture.close();
    },
  );
}
