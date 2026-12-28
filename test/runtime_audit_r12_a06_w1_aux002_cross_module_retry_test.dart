import 'package:crypto/crypto.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R12-A06-W1 AUX-002 Settings download persists once and same-release retry reuses it',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final responseClosed = Completer<void>();
      const payload = <int>[
        82,
        49,
        50,
        45,
        65,
        48,
        54,
        45,
        85,
        80,
        68,
        65,
        84,
        69,
      ];
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = payload.length;
        request.response.add(payload);
        await request.response.close();
        if (!responseClosed.isCompleted) responseClosed.complete();
      });

      const recordKey = 'ventio_update_download_record_v1';
      final update = AppUpdateInfo(
        version: '99.1.0',
        build: 9910,
        windowsUrl: 'http://127.0.0.1:${server.port}/ventio-99.1.0.exe',
        sizeBytes: payload.length,
        sha256: sha256.convert(payload).toString(),
      );
      final service = AppUpdateService();
      String? downloadedPath;
      setAppUpdateServiceForTesting(service);
      addTearDown(() async {
        await service.clearDownloadedUpdate();
        final path = downloadedPath;
        if (path != null) {
          final file = File(path);
          if (await file.parent.exists()) {
            await file.parent.delete(recursive: true);
          }
        }
        AppUpdateService.status.value = const AppUpdateUiState();
        setAppUpdateServiceForTesting(null);
      });
      AppUpdateService.status.value = AppUpdateUiState(latest: update);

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
      final downloadButton = find.ancestor(
        of: find.text(tr.text('install_update')),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      );
      expect(downloadButton, findsOneWidget);
      await tester.tap(downloadButton);
      await tester.pump();

      await tester.runAsync(() async {
        await responseClosed.future.timeout(const Duration(seconds: 5));
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (AppUpdateService.status.value.downloading &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();

      final firstPath = AppUpdateService.status.value.downloadedInstallerPath;
      expect(firstPath, isNotNull);
      downloadedPath = firstPath;
      final artifact = File(firstPath!);
      expect(requests, 1);
      expect(await artifact.readAsBytes(), payload);
      expect(await service.getDownloadedInstallerPath(update), firstPath);

      Future<Map<String, String>> readRecordMirrors() async {
        final values = <String, String>{};
        for (final table in ['settings', 'local_key_values']) {
          final row = await fixture.database.customSelect(
            "SELECT value FROM $table WHERE key = '$recordKey'",
          ).getSingle();
          values[table] = row.read<String>('value');
        }
        return values;
      }

      final recordBeforeRetry = await readRecordMirrors();
      final decodedRecord =
          jsonDecode(recordBeforeRetry['local_key_values']!) as Map;
      expect(decodedRecord['installerPath'], firstPath);
      expect(decodedRecord['version'], update.version);
      expect(decodedRecord['build'], update.build);

      final retryPath = await service.downloadUpdate(update);
      expect(retryPath, firstPath);
      expect(requests, 1);
      expect(await artifact.readAsBytes(), payload);
      expect(await readRecordMirrors(), recordBeforeRetry);

      // Same-size corruption must not be reused.
      await artifact.writeAsBytes(
        List<int>.filled(payload.length, 0), flush: true);
      final repaired = await service.downloadUpdate(update);
      addTearDown(() async {
        final directory = File(repaired).parent;
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      expect(repaired, isNot(firstPath));
      expect(requests, 2);
      expect(await File(repaired).readAsBytes(), payload);
    },
    skip: !Platform.isWindows,
  );
}
