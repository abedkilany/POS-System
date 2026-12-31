import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 sync-view actor can clear only synchronization trace lines',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(SyncDiagnosticsLog.clear);
      SyncDiagnosticsLog.clear();
      SyncDiagnosticsLog.add('[SYNC_TRACE] M03 sync trace to clear');
      SyncDiagnosticsLog.add('[DIRECT_WEBRTC] M03 unrelated trace to retain');
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w3-sync-trace-viewer',
          fullName: 'M03 sync trace viewer',
          username: 'm03-w3-sync-trace-viewer',
          passwordHash: '',
          roleId: 'm03-w3-sync-trace-viewer',
        ),
        currentRole: 'm03-w3-sync-trace-viewer',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
        },
        rememberLogin: false,
      );

      await tester.pumpWidget(
        m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('sync_monitoring_diagnostics')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, tr.text('show_log')));
      await tester.pumpAndSettle();

      final clear = find.byTooltip(tr.text('clear_sync_trace'));
      expect(clear, findsOneWidget);
      expect(tester.widget<IconButton>(clear).onPressed, isNotNull);
      await tester.tap(clear);
      await tester.pumpAndSettle();

      expect(SyncDiagnosticsLog.syncTraceLines, isEmpty);
      expect(
        SyncDiagnosticsLog.lines.value,
        contains('[DIRECT_WEBRTC] M03 unrelated trace to retain'),
      );
      expect(
        fixture.store.security.hasPermission(AppPermission.syncManage),
        isFalse,
      );
    },
  );
}
