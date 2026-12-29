import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

String _source(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('after-login scheduler isolates local and Drive backup failures', () {
    final source = _source('lib/app_split_01.dart');
    final backups = _method(source, 'Future<void> _startBackupsAfterLogin()');
    final local = backups.indexOf('LocalAutoBackupService.runDueBackup(_store)');
    final drive = backups.indexOf('GoogleDriveBackupService.runDueBackup(_store)');

    expect(local, greaterThanOrEqualTo(0));
    expect(drive, greaterThan(local));
    expect(backups.substring(local, drive), contains('catch (_)'));
    expect(backups.substring(local, drive), contains('The backup service records its own error status.'));
    expect(backups.substring(local, drive), contains('activeUser == null) return'));
    expect(backups.substring(drive), contains('catch (_)'));
  });

  test('auto due retry reconciles a lost daily ACK and completes each cadence once',
      () async {
    final directory = await Directory.systemTemp.createTemp(
      'r12_aux027_retry_atomicity_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File(
      '${directory.path}${Platform.pathSeparator}ventio.sqlite',
    );
    final secureValues = <String, String>{};
    final remoteFolders = <String, String>{
      'Daily': 'r12-aux027-retry-daily',
      'Weekly': 'r12-aux027-retry-weekly',
      'Monthly': 'r12-aux027-retry-monthly',
    };
    final remoteFiles = <Map<String, Object?>>[];
    final acceptedNames = <String>[];
    const rootFolderId = 'r12-aux027-retry-root';
    final dueAt = DateTime(2026, 1, 20, 3);
    final nextDueAt = DateTime(2026, 1, 21, 3);
    var nextFileId = 0;
    var loseFirstUploadResponse = true;
    late M03Fixture fixture;

    await http.runWithClient(
      () async {
        fixture = await M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        );
        await GoogleDriveBackupService.saveSettings(
          GoogleDriveBackupSettings(
            enabled: true,
            clientId: 'r12-aux027-retry-client',
            clientSecret: '',
            folderId: rootFolderId,
            refreshToken: 'r12-aux027-retry-refresh',
            accessToken: 'r12-aux027-retry-access',
            accessTokenExpiresAt:
                DateTime.now().add(const Duration(hours: 1)),
            dailyCount: 7,
            weeklyCount: 4,
            monthlyCount: 3,
          ),
        );

        await expectLater(
          GoogleDriveBackupService.runDueBackup(fixture.store, now: dueAt),
          throwsA(isA<http.ClientException>()),
        );
        expect(acceptedNames, ['ventio_daily_2026_01_20.vtb']);
        expect(remoteFiles, hasLength(1));
        expect(GoogleDriveBackupService.lastSuccessAt(), isNull);

        // Recover the accepted daily file and fail the late local checkpoint.
        await fixture.database.customStatement("""
          CREATE TEMP TRIGGER r14_drive_backup_marker_fault BEFORE INSERT ON settings
          WHEN NEW.key = 'google_drive_backup_last_success_v1'
          BEGIN SELECT RAISE(ABORT, 'r14 marker fault'); END
        """);
        try {
          await expectLater(
            GoogleDriveBackupService.runDueBackup(fixture.store, now: dueAt),
            throwsA(predicate<Object>((error) => error.toString().contains('r14 marker fault'))),
          );
          expect(acceptedNames, hasLength(3));
          expect(GoogleDriveBackupService.lastSuccessAt(), isNull);
        } finally {
          await fixture.database.customStatement('DROP TRIGGER r14_drive_backup_marker_fault');
        }
        await GoogleDriveBackupService.runDueBackup(fixture.store, now: dueAt);
        expect(acceptedNames.where((name) =>
            name == 'ventio_daily_2026_01_20.vtb'), hasLength(1));
        expect(acceptedNames.where((name) =>
            name == 'ventio_weekly_2026_W04.vtb'), hasLength(1));
        expect(acceptedNames.where((name) => name == 'ventio_monthly_2026_01.vtb'),
            hasLength(1));
        expect(remoteFiles, hasLength(3));
        expect(GoogleDriveBackupService.lastSuccessAt(), dueAt);

        await GoogleDriveBackupService.runDueBackup(
          fixture.store,
          now: nextDueAt,
        );
        expect(acceptedNames, hasLength(4));
        expect(acceptedNames, contains('ventio_daily_2026_01_21.vtb'));
        expect(acceptedNames.where((name) =>
            name == 'ventio_weekly_2026_W04.vtb'), hasLength(1));
        expect(acceptedNames.where((name) => name == 'ventio_monthly_2026_01.vtb'),
            hasLength(1));
        expect(GoogleDriveBackupService.lastSuccessAt(), nextDueAt);
      },
      () => MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/drive/v3/files/$rootFolderId') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'id': rootFolderId,
              'mimeType': 'application/vnd.google-apps.folder',
              'trashed': false,
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/drive/v3/files') {
          final query = request.url.queryParameters['q'] ?? '';
          if (query.contains("mimeType = 'application/vnd.google-apps.folder'")) {
            final category = remoteFolders.keys.firstWhere(
              (name) => query.contains("name = '$name'"),
              orElse: () => '',
            );
            final folderId = remoteFolders[category];
            return http.Response(
              jsonEncode(<String, Object?>{
                'files': folderId == null
                    ? const <Object?>[]
                    : <Map<String, String>>[
                        {'id': folderId, 'name': category},
                      ],
              }),
              200,
            );
          }
          if (query.contains("name contains '.vtb'")) {
            final parentId =
                RegExp("'([^']+)' in parents").firstMatch(query)?.group(1);
            final matches = remoteFiles.where((file) =>
                (file['parents'] as List<Object?>).contains(parentId));
            return http.Response(
              jsonEncode(<String, Object?>{
                'files': matches.toList(growable: false),
              }),
              200,
            );
          }
          final name = RegExp("name = '([^']+)'").firstMatch(query)?.group(1);
          final parentId =
              RegExp("'([^']+)' in parents").firstMatch(query)?.group(1);
          final matches = remoteFiles.where((file) =>
              file['name'] == name &&
              (file['parents'] as List<Object?>).contains(parentId));
          return http.Response(
            jsonEncode(<String, Object?>{
              'files': matches
                  .map((file) => <String, Object?>{'id': file['id']})
                  .toList(growable: false),
            }),
            200,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/upload/drive/v3/files') {
          final upload = request as http.Request;
          final body = String.fromCharCodes(upload.bodyBytes);
          final contentType = upload.headers.entries
              .firstWhere((entry) => entry.key.toLowerCase() == 'content-type')
              .value;
          final boundary = contentType.split('boundary=').last;
          final metadataStart = body.indexOf('\r\n\r\n') + 4;
          final metadataEnd = body.indexOf('\r\n--$boundary', metadataStart);
          final metadata =
              jsonDecode(body.substring(metadataStart, metadataEnd).trim())
                  as Map<String, dynamic>;
          final fileId = 'r12-aux027-retry-${nextFileId++}';
          final name = metadata['name'] as String;
          acceptedNames.add(name);
          remoteFiles.add(<String, Object?>{
            'id': fileId,
            'name': name,
            'parents': metadata['parents'],
            'createdTime': DateTime.now().toUtc().toIso8601String(),
            'size': upload.bodyBytes.length,
          });
          if (loseFirstUploadResponse) {
            loseFirstUploadResponse = false;
            throw http.ClientException('simulated accepted upload with lost response');
          }
          return http.Response(jsonEncode({'id': fileId}), 200);
        }
        return http.Response(
          '{"error":"unexpected isolated mock request"}',
          500,
        );
      }),
    );
  });
}
