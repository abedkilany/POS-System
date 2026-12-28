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
    'R12-A06-W1 AUX-032 Settings download record and bytes survive store reopen',
    (tester) async {
      m03UseWideView(tester);
      final directory =
          await Directory.systemTemp.createTemp('r12-a06-aux032-reopen-');
      final databaseFile = File('${directory.path}/store.sqlite');
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      String? installerPath;
      addTearDown(() async {
        await fixture.close();
        if (installerPath != null) {
          final installer = File(installerPath!);
          if (await installer.parent.exists()) {
            await installer.parent.delete(recursive: true);
          }
        }
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
        setAppUpdateServiceForTesting(null);
        AppUpdateService.status.value = const AppUpdateUiState();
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
        82,
        69,
        83,
        84,
        65,
        82,
        84,
      ];
      var installerRequests = 0;
      server.listen((request) async {
        expect(request.uri.path, '/r12-aux032-installer.exe');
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
            'version': '99.2.0',
            'build': 9920,
            'windows': <String, Object?>{
              'url':
                  'http://127.0.0.1:${server.port}/r12-aux032-installer.exe',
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
      setAppUpdateServiceForTesting(AppUpdateService(client: manifestClient));
      AppUpdateService.status.value = const AppUpdateUiState();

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

      final update = AppUpdateInfo(version: '99.2.0', build: 9920,
        sha256: sha256.convert(payload).toString(), sizeBytes: payload.length);
      installerPath = AppUpdateService.status.value.downloadedInstallerPath;
      expect(installerPath, isNotNull);
      expect(installerRequests, 1);
      final installer = File(installerPath!);
      expect(await installer.readAsBytes(), payload);
      expect(find.textContaining(tr.text('update_downloaded')), findsOneWidget);
      expect(find.widgetWithText(FilledButton, tr.text('update_now')),
          findsOneWidget);

      Future<Map<String, String>> readRecordMirrors() async {
        final values = <String, String>{};
        for (final table in ['settings', 'local_key_values']) {
          final row = await fixture.database.customSelect(
            "SELECT value FROM $table WHERE key = 'ventio_update_download_record_v1'",
          ).getSingle();
          values[table] = row.read<String>('value');
        }
        return values;
      }

      final recordBeforeReopen = await readRecordMirrors();
      final decoded = jsonDecode(recordBeforeReopen['local_key_values']!) as Map;
      expect(decoded['installerPath'], installerPath);
      expect(decoded['version'], update.version);
      expect(decoded['build'], update.build);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      addTearDown(fixture.close);
      AppUpdateService.status.value = const AppUpdateUiState();
      final reopenedService = AppUpdateService();

      expect(
        await reopenedService.getDownloadedInstallerPath(update),
        installerPath,
      );
      expect(await installer.readAsBytes(), payload);
      expect(await readRecordMirrors(), recordBeforeReopen);
    },
    skip: !Platform.isWindows,
  );
}
