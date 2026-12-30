import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, String>> _durableIdentityMirrors(M03Fixture fixture) async {
  await LocalDatabaseService.flushPendingWrites();
  final result = <String, String>{};
  for (final table in <String>['settings', 'local_key_values']) {
    final row = await fixture.database
        .customSelect(
      'SELECT value FROM $table WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable<String>('app_identity_v1'),
      ],
        )
        .getSingle();
    result[table] = row.read<String>('value');
  }
  return result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A04-W3-13 SYS-044 lost LAN wipe acknowledgement reuses the completed command',
    () async {
      // The repeated destructive command is confined to an isolated M03
      // fixture database and loopback Host.
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      addTearDown(fixture.close);
      const productId = 'r17-w3-sys044-replay-product';
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          name: 'One-shot pre-wipe product',
          code: 'R17-SYS044-REPLAY',
          price: 24,
          cost: 10,
          stock: 3,
          category: 'R17 revocation replay',
        ),
      );
      final originalIdentity = fixture.store.runtime.identity;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final acknowledgements = <Map<String, dynamic>>[];
      final requestPaths = <String>[];
      await LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: false,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
      ).save();
      server.listen((request) async {
        requestPaths.add(request.uri.path);
        if (request.method == 'GET' &&
            request.uri.path.startsWith('/changes/pull')) {
          request.response
            ..statusCode = HttpStatus.gone
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode(<String, Object?>{
              'ok': false,
              'wipeRequired': true,
              'action': 'wipe_local_data',
                'wipeCommandId': 'r17-sys044-command-1',
              }),
            );
          await request.response.close();
          return;
        }
        if (request.method == 'POST' &&
            request.uri.path == '/device-wipe-ack') {
          final body = await utf8.decoder.bind(request).join();
          acknowledgements.add(jsonDecode(body) as Map<String, dynamic>);
          expect(
            fixture.store.runtime.identity.deviceRole,
            DeviceRole.standalone,
          );
          request.response
            ..statusCode = acknowledgements.length == 1
                ? HttpStatus.serviceUnavailable
                : HttpStatus.ok
            ..write('{"ok":true,"wipeConfirmed":true}');
          await request.response.close();
          return;
        }
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });
      final lan = LanSyncService(fixture.store);

      final first = await lan.pullChangesOnly('127.0.0.1', port: server.port);
      final firstResetIdentity = fixture.store.runtime.identity;
      final firstIdentityMirrors = await _durableIdentityMirrors(fixture);
      expect(first.ok, isFalse);
      expect(first.message, contains('acknowledgement remains pending'));
      expect(firstResetIdentity.deviceRole, DeviceRole.standalone);
      expect(firstResetIdentity.deviceId, isNot(originalIdentity.deviceId));
      expect(firstResetIdentity.recoveryKey, isNot(originalIdentity.recoveryKey));
      expect(
        await LocalDatabaseService.readSecureStringStrict('app_identity_recovery_key_v1'),
        firstResetIdentity.recoveryKey,
      );
      for (final raw in firstIdentityMirrors.values) {
        expect(
          jsonDecode(raw),
          firstResetIdentity.toJson()..remove('recoveryKey'),
        );
      }
      expect(fixture.store.catalog.productById(productId), isNull);

      final replay = await lan.pullChangesOnly('127.0.0.1', port: server.port);
      final replayResetIdentity = fixture.store.runtime.identity;
      final replayIdentityMirrors = await _durableIdentityMirrors(fixture);

      expect(replay.ok, isFalse);
      expect(replay.message, 'Device revocation completed and acknowledged.');
      expect(acknowledgements, hasLength(2));
      expect(requestPaths, <String>[
        '/changes/pull',
        '/device-wipe-ack',
        '/changes/pull',
        '/device-wipe-ack',
      ]);
      expect(acknowledgements[0]['deviceId'], originalIdentity.deviceId);
      expect(acknowledgements[0]['deviceToken'], originalIdentity.deviceToken);
      expect(acknowledgements[0]['commandId'], 'r17-sys044-command-1');
      expect(acknowledgements[1]['deviceId'], originalIdentity.deviceId);
      expect(acknowledgements[1]['deviceToken'], originalIdentity.deviceToken);
      expect(acknowledgements[1]['commandId'], 'r17-sys044-command-1');
      expect(replayResetIdentity.deviceRole, DeviceRole.standalone);
      expect(replayResetIdentity.deviceId, firstResetIdentity.deviceId);
      for (final raw in replayIdentityMirrors.values) {
        expect(
          jsonDecode(raw),
          replayResetIdentity.toJson()..remove('recoveryKey'),
        );
      }
      final completion = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'lan_sync_wipe_sqlite_completion_v1'",
      ).getSingle();
      final durable = jsonDecode(completion.read<String>('value')) as List;
      expect((jsonDecode(durable.first as String) as List)[4], 'r17-sys044-command-1');
      expect(durable.last, firstResetIdentity.deviceId);
      expect(fixture.store.catalog.allProductsForDiagnostics, isEmpty);
      expect(
        fixture.store.runtime.identity.deviceId,
        isNot(originalIdentity.deviceId),
      );
    },
  );
}
