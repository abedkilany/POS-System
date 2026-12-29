import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

String _source(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

Future<void> _grantBackupExport(M03Fixture fixture) =>
    fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'r17-a05-w2-sys032-retry-actor',
        fullName: 'R17 A05 SYS-032 retry actor',
        username: 'r17-a05-w2-sys032-retry-actor',
        passwordHash: '',
        roleId: 'r17-a05-w2-sys032-retry-role',
      ),
      currentRole: 'r17-a05-w2-sys032-retry-role',
      permissions: {
        AppPermission.backupExport,
        AppPermission.backupManage,
      },
      rememberLogin: false,
    );

void main() {
  test(
      'AUD-T01C-R17-A05-W2-SYS032-RETRY-01 manual Drive backup preserves command identity across a lost upload response',
      () {
    final widgets =
        _source('lib/features/settings/settings_page_backup_widgets.dart');
    final drive = widgets.substring(
      widgets.indexOf('class _GoogleDriveBackupSettingsCardState'),
    );
    final backupNow = _method(drive, 'Future<void> _backupNow()');
    final button = drive.substring(
      drive.indexOf('label: Text(tr.text(\'backup_now\'))'),
      drive.indexOf('label: Text(tr.text(\'download_from_drive\'))'),
    );
    final service =
        _source('lib/core/services/google_drive_backup_service_split_02.dart');
    final create =
        _method(service, 'static Future<String> createBackupNow(');
    final upload = _method(service, 'static Future<String> _uploadFile(');

    expect(backupNow, contains('if (_backupRunning || !mounted) return'));
    expect(backupNow.indexOf('setState(() => _backupRunning = true)'),
        lessThan(backupNow.indexOf('GoogleDriveBackupService.createBackupNow(')));
    expect(backupNow, contains('finally'));
    expect(backupNow, contains('setState(() => _backupRunning = false)'));
    expect(button, contains('_backupRunning'));
    expect(create, contains("if (_isRunning) throw StateError('Google Drive backup is already running.')"));
    expect(backupNow, contains('prepareManualBackupOperationId()'));
    expect(backupNow, contains('operationId: operationId'));
    expect(create, contains('_findBackupByOperationId(token, manualOperationId)'));
    expect(upload, contains("'ventioBackupOperationId': operationId.trim()"));
  });

  testWidgets(
    'AUD-T01C-R17-A05-W2-SYS032-RETRY-01 lost upload response replays one pending Drive operation without a second file',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final remoteFiles = <Map<String, Object?>>[];
      var uploadAttempts = 0;
      await http.runWithClient(
        () async {
          final fixture = (await tester.runAsync(M03Fixture.open))!;
          await _grantBackupExport(fixture);
          await GoogleDriveBackupService.saveSettings(
            GoogleDriveBackupSettings(
              enabled: true,
              clientId: 'r17-a05-w2-sys032-retry-client',
              clientSecret: '',
              folderId: 'r17-a05-w2-sys032-retry-root',
              refreshToken: 'r17-a05-w2-sys032-retry-refresh',
              accessToken: 'r17-a05-w2-sys032-retry-access',
              accessTokenExpiresAt:
                  DateTime.now().add(const Duration(hours: 1)),
              dailyCount: 7,
              weeklyCount: 4,
              monthlyCount: 3,
            ),
          );
          await tester.pumpWidget(m03App(SettingsPage(
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
            store: fixture.store,
          )));
          await tester.pumpAndSettle();
          var tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
          await tester.tap(find.text(tr.text('settings_backups')));
          await tester.pumpAndSettle();
          tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
          final header = find.text(tr.text('google_drive_backup'));
          await tester.ensureVisible(header);
          await tester.tap(header);
          await tester.pumpAndSettle();
          final backupNow = find.widgetWithText(
            FilledButton,
            tr.text('backup_now'),
          );

          await tester.tap(backupNow);
          await tester.pumpAndSettle();
          final firstOperationId =
              GoogleDriveBackupService.pendingManualBackupOperationId();
          expect(firstOperationId, isNotNull);
          expect(uploadAttempts, 1);
          expect(remoteFiles, hasLength(1));
          expect(
            (remoteFiles.single['appProperties'] as Map<String, Object?>)
                ['ventioBackupOperationId'],
            firstOperationId,
          );
          tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
          final failurePrefix =
              tr.text('google_drive_backup_failed').split('{').first;
          expect(find.textContaining(failurePrefix), findsOneWidget);

          await tester.tap(backupNow);
          await tester.pumpAndSettle();
          expect(uploadAttempts, 1);
          expect(remoteFiles, hasLength(1));
          expect(
            GoogleDriveBackupService.pendingManualBackupOperationId(),
            isNull,
          );
          expect(GoogleDriveBackupService.lastSuccessAt(), isNotNull);
          tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
          expect(
            find.text(tr.text('google_drive_backup_completed')),
            findsOneWidget,
          );

          final nextOperationId =
              await GoogleDriveBackupService.prepareManualBackupOperationId();
          expect(nextOperationId, isNot(firstOperationId));
          await LocalDatabaseService.deleteString(
            'google_drive_backup_pending_manual_operation_v1',
          );
        },
        () => MockClient((request) async {
          if (request.method == 'GET' &&
              request.url.path == '/drive/v3/files/r17-a05-w2-sys032-retry-root') {
            return http.Response(
              jsonEncode(<String, Object?>{
                'id': 'r17-a05-w2-sys032-retry-root',
                'mimeType': 'application/vnd.google-apps.folder',
                'trashed': false,
              }),
              200,
            );
          }
          if (request.method == 'GET' &&
              request.url.path == '/drive/v3/files') {
            final query = request.url.queryParameters['q'] ?? '';
            if (query.contains('appProperties has')) {
              final operationId = RegExp("value='([^']+)'")
                  .firstMatch(query)
                  ?.group(1);
              final matches = remoteFiles.where((file) {
                final properties =
                    file['appProperties'] as Map<String, Object?>;
                return properties['ventioBackupOperationId'] == operationId;
              }).toList(growable: false);
              return http.Response(
                jsonEncode(<String, Object?>{'files': matches}),
                200,
              );
            }
            if (query.contains("name = 'Backup now'")) {
              return http.Response(
                '{"files":[{"id":"r17-a05-w2-sys032-retry-folder","name":"Backup now"}]}',
                200,
              );
            }
            return http.Response('{"files":[]}', 200);
          }
          if (request.method == 'POST' &&
              request.url.path == '/upload/drive/v3/files') {
            final upload = request as http.Request;
            final contentType = upload.headers.entries
                .firstWhere((entry) =>
                    entry.key.toLowerCase() == 'content-type')
                .value;
            final boundary = contentType.split('boundary=').last;
            final body = String.fromCharCodes(upload.bodyBytes);
            final metadataStart = body.indexOf('\r\n\r\n') + 4;
            final metadataEnd = body.indexOf('\r\n--$boundary', metadataStart);
            final metadata =
                jsonDecode(body.substring(metadataStart, metadataEnd).trim())
                    as Map<String, dynamic>;
            remoteFiles.add(<String, Object?>{
              'id': 'r17-a05-w2-sys032-retry-uploaded-file',
              'name': metadata['name'],
              'parents': metadata['parents'],
              'appProperties': metadata['appProperties'],
              'createdTime': DateTime.now().toUtc().toIso8601String(),
              'size': upload.bodyBytes.length,
            });
            uploadAttempts += 1;
            throw http.ClientException('simulated upload response loss');
          }
          return http.Response(
            '{"error":"unexpected isolated mock request"}',
            500,
          );
        }),
      );
    },
  );
}
