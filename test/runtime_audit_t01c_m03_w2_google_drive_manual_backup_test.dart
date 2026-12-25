import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sale_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-032 manual Host backup uploads a generated Drive archive',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await GoogleDriveBackupService.saveSettings(
      GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'm03-drive-client',
        clientSecret: '',
        folderId: 'm03-drive-root',
        refreshToken: '',
        accessToken: 'm03-drive-access',
        accessTokenExpiresAt: DateTime.utc(2099),
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      ),
    );
    const productId = 'm03-drive-backup-product';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: 'M03 Drive backup product',
        code: 'M03-DRIVE-BACKUP',
        price: 17,
        cost: 8,
        stock: 2,
        category: 'M03',
      ),
    );
    await fixture.store.commerce.createSale(
      customerName: 'M03 Drive backup customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: productId,
          productName: 'M03 Drive backup product',
          quantity: 1,
          unitPrice: 17,
        ),
      ],
    );

    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files/m03-drive-root') {
        return http.Response(
          '{"id":"m03-drive-root","mimeType":"application/vnd.google-apps.folder","trashed":false}',
          200,
        );
      }
      if (request.method == 'GET' &&
          request.url.path == '/drive/v3/files' &&
          request.url.queryParameters['q']?.contains("name = 'Backup now'") ==
              true) {
        return http.Response(
          '{"files":[{"id":"m03-manual-folder","name":"Backup now"}]}',
          200,
        );
      }
      if (request.method == 'POST' &&
          request.url.path == '/upload/drive/v3/files') {
        return http.Response('{"id":"m03-uploaded-backup"}', 200);
      }
      return http.Response('unexpected request: ${request.method} ${request.url}',
          404);
    });

    final uploadedId = await http.runWithClient(
      () => GoogleDriveBackupService.createBackupNow(
        fixture.store,
        reason: 'manual',
      ),
      () => client,
    );

    expect(uploadedId, 'm03-uploaded-backup');
    final uploads = requests
        .where((request) => request.url.path == '/upload/drive/v3/files')
        .toList();
    expect(uploads, hasLength(1));
    expect(uploads.single.method, 'POST');
    expect(uploads.single.headers['authorization'], 'Bearer m03-drive-access');
    expect(uploads.single.headers['content-type'],
        startsWith('multipart/related; boundary='));
    final multipart = latin1.decode(uploads.single.bodyBytes);
    expect(multipart, contains('"parents":["m03-manual-folder"]'));
    expect(multipart, contains('ventio_manual_'));
    expect(multipart, contains('application/zip'));
    final boundary = uploads.single.headers['content-type']!
        .split('boundary=')
        .last;
    final uploadBytes = uploads.single.bodyBytes;
    final zipMarker = utf8.encode('Content-Type: application/zip\r\n\r\n');
    final zipMarkerIndex = _indexOfBytes(uploadBytes, zipMarker);
    final zipStart = zipMarkerIndex + zipMarker.length;
    final zipEnd = _indexOfBytes(
      uploadBytes,
      utf8.encode('\r\n--$boundary--\r\n'),
      start: zipStart,
    );
    expect(zipMarkerIndex, greaterThanOrEqualTo(0));
    expect(zipEnd, greaterThan(zipStart));
    final archive =
        ZipDecoder().decodeBytes(uploadBytes.sublist(zipStart, zipEnd));
    final backup = archive.findFile('backup.json');
    expect(backup, isNotNull);
    final encryptedBackup = utf8.decode(backup!.content as List<int>);
    final clearBackup = jsonDecode(
      fixture.store.recovery.decryptBackupJson(
        encryptedBackup,
        fixture.store.runtime.identity.recoveryKey,
      ),
    ) as Map<String, dynamic>;
    expect((clearBackup['products'] as List).length, 1);
    expect((clearBackup['sales'] as List).length, 1);
    expect((clearBackup['products'] as List).single['id'], productId);
    expect(GoogleDriveBackupService.lastSuccessAt(), isNotNull);
    expect(GoogleDriveBackupService.status.value.lastError, isNull);
    expect(requests, hasLength(3));
    expect(
      requests.where((request) =>
          request.method == 'GET' &&
          request.url.path == '/drive/v3/files/m03-drive-root'),
      hasLength(1),
    );
    expect(
      requests.where((request) =>
          request.method == 'GET' && request.url.path == '/drive/v3/files'),
      hasLength(1),
    );
    expect(
      requests.where((request) =>
          request.method == 'POST' &&
          request.url.path == '/upload/drive/v3/files'),
      hasLength(1),
    );
  });
}

int _indexOfBytes(List<int> bytes, List<int> needle, {int start = 0}) {
  for (var index = start; index <= bytes.length - needle.length; index += 1) {
    var matches = true;
    for (var offset = 0; offset < needle.length; offset += 1) {
      if (bytes[index + offset] != needle[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return index;
  }
  return -1;
}
