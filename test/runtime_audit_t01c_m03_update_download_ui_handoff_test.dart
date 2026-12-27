import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M03 Settings download hands the validated installer path to update UI',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      m03UseWideView(tester);
      AppUpdateService.status.value = const AppUpdateUiState();
      addTearDown(() => AppUpdateService.status.value = const AppUpdateUiState());

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      const payload = <int>[77, 48, 51, 45, 85, 73, 45, 72, 65, 78, 68, 79, 70, 70];
      var installerRequests = 0;
      server.listen((request) async {
        expect(request.uri.path, '/m03-ui-installer.exe');
        installerRequests++;
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = payload.length;
        request.response.add(payload);
        await request.response.close();
      });

      final manifestClient = MockClient((request) async {
        expect(request.method, 'GET');
        return http.Response(
          jsonEncode(<String, Object?>{
            'version': '99.0.0',
            'build': 9991,
            'windows': <String, Object?>{
              'url': 'http://127.0.0.1:${server.port}/m03-ui-installer.exe',
              'sha256': sha256.convert(payload).toString(),
              'size': payload.length,
            },
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(manifestClient.close);
      setAppUpdateServiceForTesting(AppUpdateService(client: manifestClient));
      addTearDown(() => setAppUpdateServiceForTesting(null));

      await http.runWithClient(() async {
        await tester.pumpWidget(
          m03App(SettingsPage(
            store: fixture.store,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
          )),
        );
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(
          tester.element(find.byType(SettingsPage)),
        );
        await tester.tap(find.text(tr.text('about_ventio')).first);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(
          FilledButton,
          tr.text('check_for_updates'),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(
          FilledButton,
          tr.text('install_update'),
        ));
        await tester.pumpAndSettle();

        final update = const AppUpdateInfo(version: '99.0.0', build: 9991);
        final installedPath =
            await AppUpdateService().getDownloadedInstallerPath(update);
        expect(installerRequests, 1);
        expect(installedPath, isNotNull);
        final installer = File(installedPath!);
        addTearDown(() async {
          if (await installer.parent.exists()) {
            await installer.parent.delete(recursive: true);
          }
        });
        expect(await installer.readAsBytes(), payload);
        expect(find.textContaining(tr.text('update_downloaded')), findsOneWidget);
        expect(find.widgetWithText(FilledButton, tr.text('update_now')),
            findsOneWidget);
      }, () => manifestClient);
    },
    skip: !Platform.isWindows,
  );
}
