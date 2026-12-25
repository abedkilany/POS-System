import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('M03 SettingsPage LAN test connection reports host health',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      ),
    ))!;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requestPath = Completer<String>();
    server.listen((request) async {
      if (!requestPath.isCompleted) requestPath.complete(request.uri.path);
      request.response.statusCode = HttpStatus.ok;
      request.response.write('healthy');
      await request.response.close();
    });
    await LanSyncSettings(
      host: '127.0.0.1',
      port: server.port,
      autoSyncEnabled: false,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'm03-ui-test-connection-token',
    ).save();

    await tester.pumpWidget(
      m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(OutlinedButton, tr.text('test_connection')),
    );
    await tester.pump();
    await tester.runAsync(
      () => requestPath.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pump();

    expect(await requestPath.future, '/health');
    expect(find.textContaining(tr.text('connection_ok')), findsOneWidget);
  });
}
