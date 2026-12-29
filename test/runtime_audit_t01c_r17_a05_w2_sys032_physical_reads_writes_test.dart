import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, String>> _rows(
    M03Fixture fixture, String table, String prefix) async {
  final rows = await fixture.database.customSelect(
    'SELECT key, value FROM $table WHERE key LIKE ? ORDER BY key',
    variables: [Variable.withString('$prefix%')],
  ).get();
  return <String, String>{
    for (final row in rows) row.read<String>('key'): row.read<String>('value'),
  };
}

List<int> _multipartArchiveBytes(http.Request request) {
  final contentType = request.headers.entries
      .firstWhere((entry) => entry.key.toLowerCase() == 'content-type')
      .value;
  final boundary = contentType.split('boundary=').last;
  final body = request.bodyBytes;
  final marker = utf8.encode(
      '\r\n--$boundary\r\nContent-Type: application/zip\r\n\r\n');
  final start = _indexOf(body, marker);
  if (start < 0) throw StateError('Mock upload did not include a ZIP part.');
  final dataStart = start + marker.length;
  final ending = utf8.encode('\r\n--$boundary--\r\n');
  final end = _indexOf(body, ending, dataStart);
  if (end < 0) throw StateError('Mock upload did not close its ZIP part.');
  return body.sublist(dataStart, end);
}

int _indexOf(List<int> haystack, List<int> needle, [int from = 0]) {
  for (var i = from; i <= haystack.length - needle.length; i++) {
    var matches = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        matches = false;
        break;
      }
    }
    if (matches) return i;
  }
  return -1;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R17-A05-W2-SYS032-PHYS-01 traces Drive settings rows and controlled upload payload',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys032-physical-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final databaseFile = File(
          '${directory.path}${Platform.pathSeparator}audit.sqlite');
      final secureValues = <String, String>{};
      const rootFolderId = 'r17-sys032-root';
      const dailyFolderId = 'r17-sys032-manual';
      const uploadedId = 'r17-sys032-upload-01';
      final providerFiles = <String, List<int>>{};
      final uploadMetadata = <String, Object?>{};
      final requestTrace = <String>[];
      late M03Fixture fixture;

      await http.runWithClient(
        () async {
          fixture = await M03Fixture.open(
            file: databaseFile,
            secureStorageValues: secureValues,
          );
          final settings = GoogleDriveBackupSettings(
            enabled: true,
            clientId: 'r17-sys032-client',
            clientSecret: 'r17-sys032-secret',
            folderId: rootFolderId,
            refreshToken: 'r17-sys032-refresh',
            accessToken: 'r17-sys032-access',
            accessTokenExpiresAt: DateTime.now().add(const Duration(hours: 2)),
            dailyCount: 7,
            weeklyCount: 4,
            monthlyCount: 3,
          );
          await GoogleDriveBackupService.saveSettings(settings);
          final settingsBefore = await _rows(
              fixture, 'settings', 'google_drive_backup_');
          final mirrorBefore = await _rows(
              fixture, 'local_key_values', 'google_drive_backup_');
          final scalarKeys = <String>{
            'google_drive_backup_enabled_v1',
            'google_drive_backup_client_id_v1',
            'google_drive_backup_folder_id_v1',
            'google_drive_backup_access_token_expires_at_v1',
            'google_drive_backup_daily_count_v1',
            'google_drive_backup_weekly_count_v1',
            'google_drive_backup_monthly_count_v1',
            'google_drive_settings_recovery_v1',
          };
          expect(settingsBefore.keys.toSet(), scalarKeys);
          expect(mirrorBefore, settingsBefore);
          expect(settingsBefore['google_drive_backup_enabled_v1'], 'true');
          expect(settingsBefore['google_drive_backup_client_id_v1'],
              settings.clientId);
          expect(settingsBefore['google_drive_backup_folder_id_v1'],
              settings.folderId);
          expect(secureValues['google_drive_backup_client_secret_v1'],
              settings.clientSecret);
          expect(secureValues['google_drive_backup_refresh_token_v1'],
              settings.refreshToken);
          expect(secureValues['google_drive_backup_access_token_v1'],
              settings.accessToken);
          for (final secretKey in <String>[
            'google_drive_backup_client_secret_v1',
            'google_drive_backup_refresh_token_v1',
            'google_drive_backup_access_token_v1',
          ]) {
            expect(settingsBefore.containsKey(secretKey), isFalse);
            expect(mirrorBefore.containsKey(secretKey), isFalse);
          }

          final generatedAt = DateTime.utc(2026, 3, 4, 5, 6, 7);
          final result = await GoogleDriveBackupService.createBackupNow(
            fixture.store,
            settings: await GoogleDriveBackupService.loadSettings(),
            reason: 'manual',
            now: generatedAt,
          );
          expect(result, uploadedId);
          expect(requestTrace, contains('POST /upload/drive/v3/files'));
          expect(uploadMetadata['name'], 'ventio_manual_2026_03_04_05_06_07.vtb');
          expect(uploadMetadata['parents'], [dailyFolderId]);
          expect(providerFiles, hasLength(1));
          expect(providerFiles.containsKey(uploadedId), isTrue);

          final uploadedBytes = providerFiles[uploadedId]!;
          final providerReadback = await http.get(Uri.https(
              'www.googleapis.com', '/drive/v3/files/$uploadedId',
              const {'alt': 'media'}));
          expect(providerReadback.statusCode, 200);
          expect(providerReadback.bodyBytes, uploadedBytes);
          final archive = ZipDecoder().decodeBytes(uploadedBytes);
          final manifest = jsonDecode(utf8.decode(
            archive.findFile('manifest.json')!.content as List<int>,
          )) as Map<String, dynamic>;
          expect(manifest['reason'], 'manual');
          expect(manifest['generatedAt'], generatedAt.toIso8601String());
          expect(manifest['encrypted'], isTrue);
          final encrypted = fixture.store.recovery
              .extractBackupJsonFromLocalBackupArchiveBytes(uploadedBytes);
          expect(fixture.store.recovery.isEncryptedBackupJson(encrypted), isTrue);
          final decrypted = fixture.store.recovery.decryptBackupJson(
              encrypted, fixture.store.runtime.identity.recoveryKey);
          expect(
              fixture.store.recovery.validateBackupJson(decrypted).isValid,
              isTrue);

          final settingsAfter = await _rows(
              fixture, 'settings', 'google_drive_backup_');
          final mirrorAfter = await _rows(
              fixture, 'local_key_values', 'google_drive_backup_');
          final settingsWithoutSuccess = Map<String, String>.of(settingsAfter)
            ..remove('google_drive_backup_last_success_v1');
          expect(settingsWithoutSuccess, settingsBefore);
          expect(mirrorAfter, settingsAfter);
          expect(
            await fixture.database.customSelect(
              "SELECT value FROM settings WHERE key = 'google_drive_backup_last_success_v1'",
            ).getSingle().then((row) => row.read<String>('value')),
            generatedAt.toIso8601String(),
          );
          expect(GoogleDriveBackupService.lastSuccessAt(), generatedAt);
          expect(providerFiles[uploadedId], uploadedBytes);
        },
        () => MockClient((request) async {
          requestTrace.add('${request.method} ${request.url.path}');
          if (request.method == 'GET' &&
              request.url.path == '/drive/v3/files/$rootFolderId') {
            return http.Response(
                jsonEncode({
                  'id': rootFolderId,
                  'mimeType': 'application/vnd.google-apps.folder',
                  'trashed': false,
                }),
                200);
          }
          if (request.method == 'GET' &&
              request.url.path == '/drive/v3/files/$uploadedId' &&
              request.url.queryParameters['alt'] == 'media') {
            final bytes = providerFiles[uploadedId];
            if (bytes == null) {
              return http.Response('missing', 404);
            }
            return http.Response.bytes(bytes, 200,
                headers: const {'content-type': 'application/zip'});
          }
          if (request.method == 'GET' &&
              request.url.path == '/drive/v3/files') {
            final query = request.url.queryParameters['q'] ?? '';
            if (query.contains("mimeType = 'application/vnd.google-apps.folder'")) {
              final name = RegExp("name = '([^']+)'")
                  .firstMatch(query)
                  ?.group(1);
              return http.Response(
                jsonEncode({
                  'files': name == 'Backup now'
                      ? [
                          {'id': dailyFolderId, 'name': 'Backup now'}
                        ]
                      : <Object>[],
                }),
                200,
              );
            }
            return http.Response(jsonEncode({'files': <Object>[]}), 200);
          }
          if (request.method == 'POST' &&
              request.url.path == '/upload/drive/v3/files') {
            final upload = request as http.Request;
            final bodyText = String.fromCharCodes(upload.bodyBytes);
            final contentType = upload.headers.entries
                .firstWhere((entry) => entry.key.toLowerCase() == 'content-type')
                .value;
            final boundary = contentType.split('boundary=').last;
            final metadataStart = bodyText.indexOf('\r\n\r\n') + 4;
            final metadataEnd = bodyText.indexOf('\r\n--$boundary', metadataStart);
            uploadMetadata.addAll(jsonDecode(
                bodyText.substring(metadataStart, metadataEnd).trim()) as Map);
            providerFiles[uploadedId] = _multipartArchiveBytes(upload);
            return http.Response(jsonEncode({'id': uploadedId}), 200);
          }
          return http.Response(
              jsonEncode({'error': {'message': 'unexpected request'}}), 500);
        }),
      );
    },
  );
}
