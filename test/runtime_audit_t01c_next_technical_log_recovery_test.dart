import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';
import 'package:ventio/models/user_role.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

String _source(String path) => readDartLibrarySource(path);

String _method(String source, String prefix) =>
    extractDartMethodSource(source, prefix);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R18-A05-TECHNICAL-LOG-RECOVERY-01 cleanup retention and confirmed clear leave audit history separate',
    () {
      final logger = _source('lib/core/services/app_logging_service_split_01.dart');
      final cleanup = _method(logger, 'static Future<int> cleanup(');
      final deleteAll = _method(logger, 'static Future<int> deleteAll(');
      final diagnostics = _source('lib/features/maintenance/diagnostics_page.dart');
      final cleanupAction = _method(diagnostics, 'Future<void> _cleanupOldLogs()');
      final clearAction = _method(diagnostics, 'Future<void> _clearTechnicalLogs(');

      expect(cleanup, contains('Duration(days: 14)'));
      expect(cleanup, contains('DELETE FROM app_logs WHERE is_important = 0 AND created_at < ?'));
      expect(cleanup, isNot(contains('DELETE FROM audit_logs')));
      expect(deleteAll, contains('DELETE FROM app_logs'));
      expect(deleteAll, isNot(contains('DELETE FROM audit_logs')));
      expect(cleanupAction, contains('AppPermission.maintenanceManage'));
      expect(cleanupAction, contains('AppLogger.cleanup()'));
      expect(clearAction, contains('AppPermission.maintenanceManage'));
      expect(clearAction, contains('includeImportant = false'));
      expect(clearAction, contains('showDialog<bool>'));
      expect(clearAction, contains('if (!confirmed || !mounted) return'));
      expect(diagnostics,
          contains("label: Text(tr.text('delete_old_non_important_logs'))"));
      expect(diagnostics,
          contains("label: Text(tr.text('clear_non_important_technical_logs'))"));
      expect(clearAction, contains('AppLogger.deleteAll(includeImportant: includeImportant)'));
      expect(clearAction, isNot(contains('restore')));
      expect(clearAction, isNot(contains('undo')));
    },
  );

  test('AUX-040 scheduled retention and confirmed clear preserve important/audit logs without undo',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final db = fixture.database;
    await AppLogger.info(
      area: 't01c-recovery',
      action: 'recent-ordinary',
      message: 'recent ordinary record',
    );
    await AppLogger.info(
      area: 't01c-recovery',
      action: 'expired-ordinary',
      message: 'expired ordinary record',
    );
    await AppLogger.info(
      area: 't01c-recovery',
      action: 'expired-important',
      message: 'expired important record',
      isImportant: true,
    );
    await AppLogger.flushPending();
    await AuditLogger.record(
      entityType: 'audit_probe',
      entityId: 'AUX-040-041',
      action: 'append_only_probe',
      summary: 'audit history must survive technical log cleanup',
    );
    await AuditLogger.flushPending();
    const oldTime = '2000-01-01T00:00:00.000Z';
    await db.customUpdate(
      "UPDATE app_logs SET created_at = ? WHERE action IN ('expired-ordinary', 'expired-important')",
      variables: const <Variable<Object>>[Variable<String>(oldTime)],
    );

    final beforeCleanup = (await db.customSelect(
      "SELECT COUNT(*) AS count FROM app_logs WHERE area = 't01c-recovery'",
    ).getSingle()).read<int>('count');
    await AppLogger.cleanup();
    var rows = await db.customSelect(
      "SELECT action, is_important FROM app_logs WHERE area = 't01c-recovery' ORDER BY action",
    ).get();
    expect(beforeCleanup - rows.length, 1);
    expect(rows.map((row) => row.data['action']),
        unorderedEquals(<String>['expired-important', 'recent-ordinary']));
    expect(rows.singleWhere((row) => row.data['action'] == 'expired-important')
        .data['is_important'], 1);
    var audits = await db.customSelect(
      "SELECT COUNT(*) AS count FROM audit_logs WHERE entity_id = 'AUX-040-041'",
    ).getSingle();
    expect(audits.data['count'], 1);

    final beforeOrdinaryClear = rows.length;
    await AppLogger.deleteAll(includeImportant: false);
    rows = await db.customSelect(
      "SELECT action FROM app_logs WHERE area = 't01c-recovery'",
    ).get();
    expect(beforeOrdinaryClear - rows.length, 1);
    expect(rows.map((row) => row.data['action']), <String>['expired-important']);
    await AppLogger.deleteAll(includeImportant: true);
    expect(
      await db.customSelect(
        "SELECT id FROM app_logs WHERE area = 't01c-recovery'",
      ).get(),
      isEmpty,
    );
    audits = await db.customSelect(
      "SELECT COUNT(*) AS count FROM audit_logs WHERE entity_id = 'AUX-040-041'",
    ).getSingle();
    expect(audits.data['count'], 1);
    expect(await AuditLogger.cleanup(retention: Duration.zero), 0);
    await expectLater(AuditLogger.deleteAll(), throwsStateError);
    audits = await db.customSelect(
      "SELECT COUNT(*) AS count FROM audit_logs WHERE entity_id = 'AUX-040-041'",
    ).getSingle();
    expect(audits.data['count'], 1);
  });

  testWidgets(
    'AUX-041: authorized diagnostics clear asks first and deletes ordinary logs only',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await tester.runAsync(M03Fixture.open);
      expect(
        fixture!.store.security.hasPermission(AppPermission.maintenanceManage),
        isTrue,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await fixture!.close();
      });
      await AppLogger.info(
        area: 't01c-aux041',
        action: 'ordinary-probe',
        message: 'ordinary probe',
      );
      await AppLogger.info(
        area: 't01c-aux041',
        action: 'important-probe',
        message: 'important probe',
        isImportant: true,
      );
      await AppLogger.flushPending();
      await AuditLogger.record(
        entityType: 'audit_probe',
        entityId: 'AUX-041-WIDGET',
        action: 'append_only_probe',
        summary: 'audit history remains',
      );
      await AuditLogger.flushPending();

      await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture!.store)));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Confirm'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      var rows = await tester.runAsync(
        () => fixture!.database.customSelect(
          "SELECT action FROM app_logs WHERE area = 't01c-aux041' ORDER BY action",
        ).get(),
      );
      expect(rows!.map((row) => row.data['action']),
          unorderedEquals(<String>['important-probe', 'ordinary-probe']));

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      rows = await tester.runAsync(
        () => fixture!.database.customSelect(
          "SELECT action FROM app_logs WHERE area = 't01c-aux041' ORDER BY action",
        ).get(),
      );
      expect(rows!.map((row) => row.data['action']), <String>['important-probe']);
      final audit = await tester.runAsync(
        () => fixture!.database.customSelect(
          "SELECT COUNT(*) AS count FROM audit_logs WHERE entity_id = 'AUX-041-WIDGET'",
        ).getSingle(),
      );
      expect(audit!.data['count'], 1);
    },
  );
}
