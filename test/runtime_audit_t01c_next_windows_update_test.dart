import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart' as m03;

/// A06's approved reversal boundary is deliberately narrow: automatic update
/// checking and browser/download dispatch never roll back an installed version.
/// Recovery requires a previously trusted compatible installer plus a verified
/// pre-update backup. Installer rollback and backup restoration are outside the
/// owned seams here; no production install or recovery claim is made by these
/// witnesses. Central review must keep that external recovery scope explicit.
const _aux034ExternalRecoveryBoundary = <String, String>{
  'status': 'EXTERNAL_ONLY_NOT_RUN',
  'baselineCommit': 'cfd7d024ca7cda609101319cdbfd89bb0b3781ac',
  'sourcePath': 'lib/core/services/app_update_service_io.dart',
  'selector': 'AppUpdateService.launchInstaller',
  'requiredRecovery':
      'trusted previous installer and verified compatible pre-update backup',
  'ownedEvidence': 'MainShell update check does not install or roll back',
};

/// The selected-release dialog and browser launcher are owned by A03 at this
/// read-only A06 path. These records scope exactly what cannot be credited here:
/// no picker dispatch, role authorization, physical download completion, or
/// post-reopen external-provider readback is claimed by A06.
const _aux035ExternalDownloadBoundary = <String, Map<String, String>>{
  'AUX-035.invalid_boundary': <String, String>{
    'status': 'EXTERNAL_ONLY_NOT_RUN',
    'baselineCommit': 'cfd7d024ca7cda609101319cdbfd89bb0b3781ac',
    'path': 'lib/features/security/login_gate_page_methods_02.dart',
    'selector': '_showWindowsInstallerReleases',
    'scope': 'A03 owns release/platform/artifact validation before dispatch',
  },
  'AUX-035.normal': <String, String>{
    'status': 'EXTERNAL_ONLY_NOT_RUN',
    'baselineCommit': 'cfd7d024ca7cda609101319cdbfd89bb0b3781ac',
    'path': 'lib/features/security/login_gate_page_methods_02.dart',
    'selector': 'WindowsReleaseCatalogService().download(item)',
    'scope': 'A03 owns selected Windows release browser dispatch',
  },
  'AUX-035.permissions': <String, String>{
    'status': 'EXTERNAL_ONLY_NOT_RUN',
    'baselineCommit': 'cfd7d024ca7cda609101319cdbfd89bb0b3781ac',
    'path': 'lib/features/security/login_gate_page_methods_02.dart',
    'selector': '_showWindowsInstallerReleases entry and download button',
    'scope': 'A03 owns role gate on the picker entry and download button',
  },
  'AUX-035.physical_reads_writes': <String, String>{
    'status': 'EXTERNAL_ONLY_NOT_RUN',
    'baselineCommit': 'cfd7d024ca7cda609101319cdbfd89bb0b3781ac',
    'path': 'lib/features/security/login_gate_page_methods_02.dart',
    'selector': 'WindowsReleaseCatalogService().download(item)',
    'scope': 'browser or installer owns external bytes; dispatch is not completion',
  },
  'AUX-035.restart': <String, String>{
    'status': 'EXTERNAL_ONLY_NOT_RUN',
    'baselineCommit': 'cfd7d024ca7cda609101319cdbfd89bb0b3781ac',
    'path': 'lib/features/security/login_gate_page_methods_02.dart',
    'selector': 'WindowsReleaseCatalogService().fetchReleases',
    'scope': 'only A03/provider readback can establish external download state',
  },
};

class _UpdateLaunchRecorder extends AppUpdateService {
  _UpdateLaunchRecorder({required super.client});

  final launches = <String>[];

  @override
  Future<void> launchInstaller(String installerPath) async {
    launches.add(installerPath);
    throw StateError('Controlled witness stopped before operating-system launch');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    allowUpdateChecksInDebugModeForTesting = true;
    AppUpdateService.status.value = const AppUpdateUiState();
  });

  tearDown(() {
    allowUpdateChecksInDebugModeForTesting = false;
    AppUpdateService.status.value = const AppUpdateUiState();
    setAppUpdateServiceForTesting(null);
  });

  testWidgets(
    'AUX-056 normal, cross-module, physical readback, restart, and retry keep one validated release artifact',
    (tester) async {
      m03.m03UseWideView(tester);
      final databaseDirectory = await Directory.systemTemp.createTemp(
        't01c-next-windows-update-db-',
      );
      addTearDown(() => databaseDirectory.delete(recursive: true));
      final databaseFile = File('${databaseDirectory.path}/business.sqlite');
      var fixture = await m03.M03Fixture.open(file: databaseFile);
      addTearDown(fixture.close);
      const payload = <int>[82, 49, 56, 45, 65, 85, 88, 48, 53, 54];
      const nextPayload = <int>[82, 49, 56, 45, 65, 85, 88, 48, 53, 55];
      final digest = sha256.convert(payload).toString();
      var releaseVersion = '99.8.0';
      var releaseBuild = 9980;
      var artifactPath = '/selected-installer.exe';
      var selectedPayload = payload;
      final downloadServer =
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => downloadServer.close(force: true));
      var physicalDownloadRequests = 0;
      downloadServer.listen((request) async {
        expect(request.uri.path, artifactPath);
        physicalDownloadRequests++;
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = selectedPayload.length;
        request.response.add(selectedPayload);
        await request.response.close();
      });

      final manifestRequests = <http.Request>[];
      final manifestClient = MockClient((request) async {
        manifestRequests.add(request);
        return http.Response(
          jsonEncode(<String, Object?>{
            'version': releaseVersion,
            'build': releaseBuild,
            'windows': <String, Object?>{
              'url': 'http://127.0.0.1:${downloadServer.port}$artifactPath',
              'sha256': sha256.convert(selectedPayload).toString(),
              'size': selectedPayload.length,
            },
          }),
          HttpStatus.ok,
        );
      });
      addTearDown(manifestClient.close);
      final service = _UpdateLaunchRecorder(client: manifestClient);
      setAppUpdateServiceForTesting(service);

      Future<void> mountShell() async {
        await tester.pumpWidget(
          m03.m03App(
            MainShell(
              onLocaleChanged: (_) {},
              onThemeModeChanged: (_) {},
              themeMode: ThemeMode.light,
              store: fixture.store,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await mountShell();
      final tr = AppLocalizations.of(tester.element(find.byType(MainShell)));
      final updateAvailable = find.byTooltip(
        tr.format('update_available_tooltip', {'version': '99.8.0+9980'}),
      );
      expect(manifestRequests, hasLength(1));
      expect(updateAvailable, findsOneWidget);
      expect(AppUpdateService.status.value.latest?.displayVersion,
          '99.8.0+9980');
      expect(AppUpdateService.status.value.installing, isFalse);
      expect(service.launches, isEmpty);

      await tester.tap(updateAvailable);
      await tester.pumpAndSettle();
      expect(physicalDownloadRequests, 1);
      expect(AppUpdateService.status.value.downloading, isFalse);
      final installerPath =
          AppUpdateService.status.value.downloadedInstallerPath;
      expect(installerPath, isNotNull);
      expect(await File(installerPath!).readAsBytes(), payload);
      final savedRecord = await fixture.database.customSelect(
        "SELECT value FROM local_key_values WHERE key = "
        "'ventio_update_download_record_v1'",
      ).getSingle();
      final record = jsonDecode(savedRecord.read<String>('value')) as Map;
      expect(record['version'], '99.8.0');
      expect(record['build'], 9980);
      expect(record['installerPath'], installerPath);
      expect(record['sha256'], digest);
      expect(find.widgetWithText(FilledButton, tr.text('update_now')),
          findsOneWidget);
      expect(service.launches, isEmpty);

      // Clear only in-memory state and remount against the same durable store.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      AppUpdateService.status.value = const AppUpdateUiState();
      await fixture.close();
      fixture = await m03.M03Fixture.open(file: databaseFile);
      await mountShell();

      expect(manifestRequests, hasLength(2));
      expect(physicalDownloadRequests, 1);
      expect(AppUpdateService.status.value.downloadedInstallerPath,
          installerPath);
      expect(await File(installerPath).readAsBytes(), payload);
      expect(find.widgetWithText(FilledButton, tr.text('update_now')),
          findsOneWidget);
      expect(service.launches, isEmpty);
      final records = await fixture.database.customSelect(
        "SELECT value FROM local_key_values WHERE key = "
        "'ventio_update_download_record_v1'",
      ).get();
      expect(records, hasLength(1));
      expect(jsonDecode(records.single.read<String>('value')),
          containsPair('installerPath', installerPath));

      // Corrupt the same bytes after process/SQLite reopen. The updater must
      // reject the durable record by digest instead of restoring a stale path.
      const staleBytes = <int>[83, 84, 65, 76, 69, 45, 65, 82, 84, 73, 70, 65, 67, 84];
      await File(installerPath).writeAsBytes(staleBytes, flush: true);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      AppUpdateService.status.value = const AppUpdateUiState();
      await mountShell();

      expect(manifestRequests, hasLength(3));
      expect(physicalDownloadRequests, 1,
          reason: 'restart validation does not automatically fetch a replacement');
      expect(AppUpdateService.status.value.latest?.displayVersion,
          '99.8.0+9980');
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      expect(AppUpdateService.status.value.installing, isFalse);
      expect(find.widgetWithText(FilledButton, tr.text('update_now')),
          findsNothing);
      expect(await File(installerPath).readAsBytes(), staleBytes);
      final rejectedRecord = await fixture.database.customSelect(
        "SELECT value FROM local_key_values WHERE key = "
        "'ventio_update_download_record_v1'",
      ).get();
      expect(rejectedRecord, isEmpty,
          reason: 'a digest mismatch clears the invalid durable artifact record');
      expect(service.launches, isEmpty);

      // A genuinely different release identity remains eligible after the
      // completed first release has been read back on reopen.
      releaseVersion = '99.9.0';
      releaseBuild = 9990;
      artifactPath = '/selected-installer-next.exe';
      selectedPayload = nextPayload;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      AppUpdateService.status.value = const AppUpdateUiState();
      await mountShell();
      final nextUpdate = find.byTooltip(
        tr.format('update_available_tooltip', {'version': '99.9.0+9990'}),
      );
      expect(manifestRequests, hasLength(4));
      expect(nextUpdate, findsOneWidget);
      await tester.tap(nextUpdate);
      await tester.pumpAndSettle();
      expect(physicalDownloadRequests, 2);
      final nextInstallerPath =
          AppUpdateService.status.value.downloadedInstallerPath;
      expect(nextInstallerPath, isNot(installerPath));
      expect(await File(nextInstallerPath!).readAsBytes(), nextPayload);
      final nextRecord = await fixture.database.customSelect(
        "SELECT value FROM local_key_values WHERE key = "
        "'ventio_update_download_record_v1'",
      ).getSingle();
      expect(jsonDecode(nextRecord.read<String>('value')),
          containsPair('version', '99.9.0'));
      expect(service.launches, isEmpty);
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'AUX-056 concurrency: two mounted MainShells share one download artifact',
    (tester) async {
      m03.m03UseWideView(tester);
      final fixture = await m03.m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      final installerDirectory = await Directory.systemTemp.createTemp(
        't01c-next-invalid-manifest-existing-installer-',
      );
      addTearDown(() => installerDirectory.delete(recursive: true));
      final previousBytes = <int>[80, 82, 69, 86, 73, 79, 85, 83, 45, 82, 69, 76, 69, 65, 83, 69];
      final previousInstaller = File(
        '${installerDirectory.path}/previous-installer.exe',
      );
      await previousInstaller.writeAsBytes(previousBytes, flush: true);
      final previousRecord = <String, Object?>{
        'version': '99.7.0',
        'build': 9970,
        'installerPath': previousInstaller.path,
        'sha256': sha256.convert(previousBytes).toString(),
        'downloadedAt': DateTime.utc(2026, 12, 30).toIso8601String(),
      };
      await LocalDatabaseService.setString(
        'ventio_update_download_record_v1',
        jsonEncode(previousRecord),
      );
      final response = Completer<http.Response>();
      var requestCount = 0;
      const payload = <int>[65, 85, 88, 48, 53, 54, 45, 67, 79, 78, 67];
      final digest = sha256.convert(payload).toString();
      final downloadServer =
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => downloadServer.close(force: true));
      var physicalDownloadRequests = 0;
      final downloadStarted = Completer<void>();
      final finishDownload = Completer<void>();
      addTearDown(() {
        if (!finishDownload.isCompleted) finishDownload.complete();
      });
      downloadServer.listen((request) async {
        expect(request.uri.path, '/concurrent-installer.exe');
        physicalDownloadRequests++;
        if (!downloadStarted.isCompleted) downloadStarted.complete();
        await finishDownload.future;
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = payload.length;
        request.response.add(payload);
        await request.response.close();
      });
      final client = MockClient((request) {
        requestCount++;
        return response.future;
      });
      addTearDown(client.close);
      setAppUpdateServiceForTesting(AppUpdateService(client: client));

      await tester.pumpWidget(
        m03.m03App(
          IndexedStack(
            children: <Widget>[
              MainShell(
                onLocaleChanged: (_) {},
                onThemeModeChanged: (_) {},
                themeMode: ThemeMode.light,
                store: fixture.store,
              ),
              MainShell(
                onLocaleChanged: (_) {},
                onThemeModeChanged: (_) {},
                themeMode: ThemeMode.light,
                store: fixture.store,
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      await Future<void>.delayed(Duration.zero);
      expect(find.byType(MainShell), findsNWidgets(2));
      expect(requestCount, 1);
      response.complete(http.Response(
        jsonEncode(<String, Object?>{
          'version': '99.9.0',
          'build': 9990,
          'windows': <String, Object?>{
            'url':
                'http://127.0.0.1:${downloadServer.port}/concurrent-installer.exe',
            'sha256': digest,
            'size': payload.length,
          },
        }),
        HttpStatus.ok,
      ));
      await tester.pumpAndSettle();

      expect(requestCount, 1);
      expect(AppUpdateService.status.value.latest?.displayVersion,
          '99.9.0+9990');
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      expect(AppUpdateService.status.value.installing, isFalse);
      final tr = AppLocalizations.of(tester.element(find.byType(MainShell)));

      final updateAvailable = find.byTooltip(
        tr.format('update_available_tooltip', {'version': '99.9.0+9990'}),
      );
      expect(updateAvailable, findsNWidgets(2));
      await tester.tap(updateAvailable.first);
      await tester.pump();
      await tester.runAsync(() => downloadStarted.future);
      await tester.pump();
      expect(physicalDownloadRequests, 1);

      await tester.tap(updateAvailable.last);
      await tester.pump(const Duration(milliseconds: 100));
      expect(physicalDownloadRequests, 1,
          reason: 'the other shell cannot start a second physical download');
      finishDownload.complete();
      await tester.pumpAndSettle();

      expect(physicalDownloadRequests, 1);
      final installerPath =
          AppUpdateService.status.value.downloadedInstallerPath;
      expect(installerPath, isNotNull);
      expect(await File(installerPath!).readAsBytes(), payload);
      final records = await fixture.database.customSelect(
        "SELECT value FROM local_key_values WHERE key = "
        "'ventio_update_download_record_v1'",
      ).get();
      expect(records, hasLength(1));
      final record = jsonDecode(records.single.read<String>('value')) as Map;
      expect(record['version'], '99.9.0');
      expect(record['build'], 9990);
      expect(record['installerPath'], installerPath);
      expect(record['sha256'], digest);
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'AUX-056 invalid boundary: mounted startup rejects an invalid manifest without promoting a release',
    (tester) async {
      m03.m03UseWideView(tester);
      final fixture = await m03.m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        return http.Response(
          jsonEncode(<String, Object?>{
            'version': 'not-a-version',
            'build': 0,
            'windows': <String, Object?>{
              'url': 'file:///bad-installer.exe',
            },
          }),
          HttpStatus.ok,
        );
      });
      addTearDown(client.close);
      setAppUpdateServiceForTesting(AppUpdateService(client: client));

      await tester.pumpWidget(
        m03.m03App(
          MainShell(
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
            store: fixture.store,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(MainShell)));

      expect(requestCount, 1);
      expect(AppUpdateService.status.value.latest, isNull);
      expect(AppUpdateService.status.value.lastError, isNotEmpty);
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      expect(find.byTooltip(tr.format('update_available_tooltip', {
        'version': 'not-a-version+0',
      })), findsNothing);
      final records = await fixture.database.customSelect(
        "SELECT key FROM local_key_values WHERE key = "
        "'ventio_update_download_record_v1'",
      ).get();
      expect(records, hasLength(1));
      final retainedRecord = await fixture.database.customSelect(
        "SELECT value FROM local_key_values WHERE key = "
        "'ventio_update_download_record_v1'",
      ).getSingle();
      expect(jsonDecode(retainedRecord.read<String>('value')), previousRecord,
          reason: 'invalid metadata cannot overwrite a previously validated artifact record');
      expect(await previousInstaller.readAsBytes(), previousBytes);
    },
    skip: !Platform.isWindows,
  );

  test(
    'AUX-034 and AUX-035 remain explicit external recovery and browser boundaries',
    () {
      expect(_aux034ExternalRecoveryBoundary['status'], 'EXTERNAL_ONLY_NOT_RUN');
      expect(_aux034ExternalRecoveryBoundary['baselineCommit'],
          'cfd7d024ca7cda609101319cdbfd89bb0b3781ac');
      expect(_aux034ExternalRecoveryBoundary['selector'], isNotEmpty);
      expect(
        _aux034ExternalRecoveryBoundary['requiredRecovery'],
        'trusted previous installer and verified compatible pre-update backup',
      );
      expect(_aux035ExternalDownloadBoundary, hasLength(5));
      expect(
        _aux035ExternalDownloadBoundary.keys,
        containsAll(<String>[
          'AUX-035.invalid_boundary',
          'AUX-035.normal',
          'AUX-035.permissions',
          'AUX-035.physical_reads_writes',
          'AUX-035.restart',
        ]),
      );
      expect(
        _aux035ExternalDownloadBoundary.values.every(
          (evidence) => evidence['status'] == 'EXTERNAL_ONLY_NOT_RUN',
        ),
        isTrue,
      );
      expect(
        _aux035ExternalDownloadBoundary.values.every(
          (evidence) =>
              evidence['baselineCommit'] ==
                  'cfd7d024ca7cda609101319cdbfd89bb0b3781ac' &&
              (evidence['selector']?.isNotEmpty ?? false),
        ),
        isTrue,
      );
      expect(
        _aux035ExternalDownloadBoundary.values.every(
          (evidence) =>
              evidence['path'] ==
              'lib/features/security/login_gate_page_methods_02.dart',
        ),
        isTrue,
      );
    },
  );
}
