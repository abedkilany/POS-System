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

  test('after-login route orders local then Drive due backup with session checks',
      () {
    final source = _source('lib/app_split_01.dart');
    final backups = _method(source, 'Future<void> _startBackupsAfterLogin()');
    final localIndex = backups.indexOf('LocalAutoBackupService.runDueBackup(_store)');
    final driveIndex = backups.indexOf('GoogleDriveBackupService.runDueBackup(_store)');

    expect(backups, contains('Future<void>.delayed(const Duration(seconds: 15))'));
    expect(backups, contains('if (!mounted || _store.security.activeUser == null) return'));
    expect(localIndex, greaterThanOrEqualTo(0));
    expect(driveIndex, greaterThan(localIndex));
    expect(backups.substring(localIndex, driveIndex), contains('catch (_)'));
    expect(backups.substring(localIndex, driveIndex), contains('activeUser == null) return'));
    expect(backups.substring(driveIndex), contains('catch (_)'));
  });

  test('due Drive backup uploads one daily artifact and restart rechecks provider state',
      () async {
    final directory = await Directory.systemTemp.createTemp(
      'r12_aux027_due_restart_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File(
      '${directory.path}${Platform.pathSeparator}ventio.sqlite',
    );
    final secureValues = <String, String>{};
    final remoteFolders = <String, String>{
      'Daily': 'r12-aux027-daily-folder',
      'Weekly': 'r12-aux027-weekly-folder',
      'Monthly': 'r12-aux027-monthly-folder',
    };
    final remoteFiles = <Map<String, Object?>>[];
    final uploadedNames = <String>[];
    const rootFolderId = 'r12-aux027-root-folder';
    final dueAt = DateTime(2026, 1, 20, 3);
    var nextFileId = 0;
    var providerRequests = 0;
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
            clientId: 'r12-aux027-client',
            clientSecret: '',
            folderId: rootFolderId,
            refreshToken: 'r12-aux027-refresh',
            accessToken: 'r12-aux027-access',
            accessTokenExpiresAt:
                DateTime.now().add(const Duration(hours: 1)),
            dailyCount: 7,
            weeklyCount: 4,
            monthlyCount: 3,
          ),
        );

        await GoogleDriveBackupService.runDueBackup(
          fixture.store,
          now: DateTime(2026, 1, 20, 2, 14),
        );
        expect(uploadedNames, isEmpty);
        expect(providerRequests, 0);
        await GoogleDriveBackupService.runDueBackup(
          fixture.store,
          now: dueAt,
        );
        expect(
          uploadedNames.where((name) => name == 'ventio_daily_2026_01_20.vtb'),
          hasLength(1),
        );
        expect(uploadedNames, contains('ventio_weekly_2026_W04.vtb'));
        expect(uploadedNames, contains('ventio_monthly_2026_01.vtb'));
        expect(GoogleDriveBackupService.lastSuccessAt(), dueAt);
        expect(remoteFiles, hasLength(3));

        await fixture.close();
        fixture = await M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        );
        await GoogleDriveBackupService.runDueBackup(
          fixture.store,
          now: dueAt,
        );

        expect(uploadedNames, hasLength(3));
        expect(
          uploadedNames.where((name) => name == 'ventio_daily_2026_01_20.vtb'),
          hasLength(1),
        );
        expect(GoogleDriveBackupService.lastSuccessAt(), dueAt);
      },
      () => MockClient((request) async {
        providerRequests++;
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
            final matches = remoteFiles.where((file) {
              final parents = file['parents'] as List<Object?>;
              return parents.contains(parentId);
            }).toList(growable: false);
            return http.Response(
              jsonEncode(<String, Object?>{'files': matches}),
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
              'files': matches.map((file) => {'id': file['id']}).toList(),
            }),
            200,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/upload/drive/v3/files') {
          final upload = request as http.Request;
          final body = String.fromCharCodes(upload.bodyBytes);
          final metadataStart = body.indexOf('\r\n\r\n') + 4;
          final boundary = upload.headers.entries
              .firstWhere((entry) => entry.key.toLowerCase() == 'content-type')
              .value
              .split('boundary=')
              .last;
          final metadataEnd = body.indexOf('\r\n--$boundary', metadataStart);
          final metadata =
              jsonDecode(body.substring(metadataStart, metadataEnd).trim())
                  as Map<String, dynamic>;
          final fileId = 'r12-aux027-file-${nextFileId++}';
          final name = metadata['name'] as String;
          uploadedNames.add(name);
          remoteFiles.add(<String, Object?>{
            'id': fileId,
            'name': name,
            'parents': metadata['parents'],
            'createdTime': dueAt.toUtc().toIso8601String(),
            'size': upload.bodyBytes.length,
          });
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
