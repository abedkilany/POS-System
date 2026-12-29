import 'dart:io';
import 'dart:isolate';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/features/shared/sync_monitoring_section.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('SYS-043 physical clear is trace-only and authorization is rechecked on the actual control', (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    final store = fixture.store;
    await tester.runAsync(() async {
      await store.sync.ensureLoaded();
      SyncDiagnosticsLog.clear();
      SyncDiagnosticsLog.add('[SYNC_TRACE] R15 trace to clear');
      SyncDiagnosticsLog.add('[AUDIT] R15 non-trace must survive');
    });
    addTearDown(SyncDiagnosticsLog.clear);
    await tester.pumpWidget(m03App(Scaffold(body: SingleChildScrollView(
      child: SyncMonitoringSection(store: store),
    ))));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SyncMonitoringSection)));
    await tester.tap(find.text(tr.text('sync_monitoring_diagnostics')));
    await tester.pumpAndSettle();
    final show = find.text(tr.text('show_log'));
    await tester.ensureVisible(show);
    await tester.tap(show);
    await tester.pumpAndSettle();
    final clear = find.byTooltip(tr.text('clear_sync_trace'));
    await tester.ensureVisible(clear);
    final callback = tester.widget<IconButton>(clear).onPressed;
    expect(callback, isNotNull);
    Future<Map<String, List<Map<String, Object?>>>> snapshot() async {
      final result = <String, List<Map<String, Object?>>>{};
      for (final table in ['settings', 'local_key_values', 'sync_events',
        'sync_queue', 'pending_sync_changes']) {
        result[table] = (await fixture.database.customSelect('SELECT * FROM $table').get())
            .map((row) => row.data).toList();
      }
      return result;
    }
    final before = await tester.runAsync(snapshot);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(SyncDiagnosticsLog.syncTraceLines, isEmpty);
    expect(SyncDiagnosticsLog.dump(), contains('R15 non-trace must survive'));
    expect(await tester.runAsync(snapshot), before);

    SyncDiagnosticsLog.add('[SYNC_TRACE] R15 protected trace');
    await tester.runAsync(() async {
      await store.security.applySessionUser(
        activeUser: const AppUser(id: 'r15-viewer', fullName: 'Viewer',
          username: 'r15-viewer', passwordHash: '', roleId: 'viewer'),
        currentRole: 'viewer', permissions: {AppPermission.syncView},
        rememberLogin: false,
      );
    });
    await tester.pumpAndSettle();
    final deniedBefore = SyncDiagnosticsLog.dump();
    callback!();
    expect(SyncDiagnosticsLog.dump(), deniedBefore);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('SYS-043 restart preserves durable settings and initializes an empty process-local trace', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final directory = await Directory.systemTemp.createTemp('r15-trace-restart-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/trace.sqlite');
    final secure = <String, String>{};
    var fixture = await M03Fixture.open(file: file, secureStorageValues: secure);
    await fixture.database.customStatement(
      "INSERT OR REPLACE INTO settings(key,value,updated_at) VALUES ('r15_trace_sentinel','untouched','2026-01-01')");
    SyncDiagnosticsLog.clear();
    addTearDown(SyncDiagnosticsLog.clear);
    SyncDiagnosticsLog.add('[SYNC_TRACE] R15 old trace');
    SyncDiagnosticsLog.add('R15 nontrace process-local history');
    SyncDiagnosticsLog.clearSyncTrace();
    expect(SyncDiagnosticsLog.syncTraceLines, isEmpty);
    expect(SyncDiagnosticsLog.dump(), contains('R15 nontrace process-local history'));
    final scope = fixture.store.runtime.identity.storeId;
    await fixture.close();
    fixture = await M03Fixture.open(file: file, secureStorageValues: secure);
    expect(fixture.store.runtime.identity.storeId, scope);
    final row = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'r15_trace_sentinel'").getSingle();
    expect(row.data['value'], 'untouched');
    // A fresh isolate has fresh statics, as at a fresh process launch. Existing
    // trace and non-trace process memory are not persisted to this database.
    expect(await Isolate.run(() => SyncDiagnosticsLog.dump()), isEmpty);
  });
}
