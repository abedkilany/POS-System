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

class _R12UpdateLaunchRecorder extends AppUpdateService {
  _R12UpdateLaunchRecorder({required super.client});

  final launches = <String>[];

  @override
  Future<void> launchInstaller(String installerPath) async {
    launches.add(installerPath);
    throw StateError('R12 injected stop before operating-system launch');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R12-A06-W1 AUX-034 Settings hands the validated installer path to the launch service',
    (tester) async {
      final directory =
          await Directory.systemTemp.createTemp('r12-a06-aux034-handoff-');
      addTearDown(() => directory.delete(recursive: true));
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(file: File('${directory.path}/store.sqlite')),
      ))!;
      addTearDown(fixture.close);
      m03UseWideView(tester);
      AppUpdateService.status.value = const AppUpdateUiState();
      addTearDown(() {
        AppUpdateService.status.value = const AppUpdateUiState();
        setAppUpdateServiceForTesting(null);
      });

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      const payload = <int>[
        82,
        49,
        50,
        45,
        65,
        48,
        54,
        45,
        65,
        85,
        88,
        48,
        51,
        52,
      ];
      var installerRequests = 0;
      server.listen((request) async {
        expect(request.uri.path, '/r12-aux034-installer.exe');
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
            'version': '99.3.0',
            'build': 9930,
            'windows': <String, Object?>{
              'url':
                  'http://127.0.0.1:${server.port}/r12-aux034-installer.exe',
              'sha256': sha256.convert(payload).toString(),
              'size': payload.length,
            },
          }),
          HttpStatus.ok,
          headers: const <String, String>{
            'content-type': 'application/json',
          },
        );
      });
      addTearDown(manifestClient.close);
      final service = _R12UpdateLaunchRecorder(client: manifestClient);
      setAppUpdateServiceForTesting(service);

      await tester.pumpWidget(
        m03App(
          SettingsPage(
            store: fixture.store,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('about_ventio')).first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('check_for_updates')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('install_update')),
      );
      await tester.pumpAndSettle();

      final update = AppUpdateInfo(version: '99.3.0', build: 9930,
        sha256: sha256.convert(payload).toString(), sizeBytes: payload.length);
      final installerPath =
          await AppUpdateService().getDownloadedInstallerPath(update);
      expect(installerRequests, 1);
      expect(installerPath, isNotNull);
      final installer = File(installerPath!);
      addTearDown(() async {
        if (await installer.parent.exists()) {
          await installer.parent.delete(recursive: true);
        }
      });
      expect(await installer.readAsBytes(), payload);
      expect(find.textContaining(tr.text('update_downloaded')), findsOneWidget);
      expect(find.widgetWithText(FilledButton, tr.text('update_now')),
          findsOneWidget);

      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('update_now')),
      );
      await tester.pumpAndSettle();

      expect(service.launches, <String>[installerPath]);
      expect(
        find.widgetWithText(FilledButton, tr.text('update_now')),
        findsOneWidget,
      );
      expect(await installer.readAsBytes(), payload);
      expect(
        await AppUpdateService().getDownloadedInstallerPath(update),
        installerPath,
      );
    },
    skip: !Platform.isWindows,
  );
}
