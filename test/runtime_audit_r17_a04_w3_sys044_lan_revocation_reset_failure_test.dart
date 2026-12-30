import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, dynamic>> _durableProduct(
  M03Fixture fixture,
  String productId,
) async {
  final row = await fixture.database
      .customSelect(
    'SELECT * FROM products WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(productId)],
      )
      .getSingle();
  return row.data;
}

Future<Map<String, String?>> _durableIdentityMirrors(M03Fixture fixture) async {
  final result = <String, String?>{};
  for (final table in <String>['settings', 'local_key_values']) {
    final rows = await fixture.database
        .customSelect(
      'SELECT value FROM $table WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable<String>('app_identity_v1'),
      ],
        )
        .get();
    result[table] = rows.isEmpty ? null : rows.single.read<String>('value');
  }
  return result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A04-W3-12 SYS-044 LAN revocation withholds ACK after a late durable reset fault',
    () async {
      // This destructive path is exercised only against the dedicated M03
      // fixture database; it never targets a live installation.
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      addTearDown(fixture.close);
      const productId = 'r17-w3-sys044-local-product';
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          name: 'Preserved SQL product preimage',
          code: 'R17-SYS044',
          price: 44,
          cost: 20,
          stock: 4,
          category: 'R17 revocation reset',
        ),
      );
      final oldIdentity = fixture.store.runtime.identity;
      final durableProductPreimage = await _durableProduct(fixture, productId);
      final identityMirrorsBefore = await _durableIdentityMirrors(fixture);
      for (final raw in identityMirrorsBefore.values) {
        expect(
          jsonDecode(raw!),
          oldIdentity.toJson()..remove('recoveryKey'),
        );
      }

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
                'wipeCommandId': 'r17-sys044-failure-command',
              }),
            );
          await request.response.close();
          return;
        }
        if (request.method == 'POST' &&
            request.uri.path == '/device-wipe-ack') {
          final body = await utf8.decoder.bind(request).join();
          acknowledgements.add(jsonDecode(body) as Map<String, dynamic>);
          request.response
            ..statusCode = HttpStatus.ok
            ..write('{"ok":true,"wipeConfirmed":true}');
          await request.response.close();
          return;
        }
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });

      await fixture.database.customStatement('''
        CREATE TRIGGER r17_sys044_abort_products_reset
        BEFORE UPDATE ON products
        WHEN OLD.id = '$productId' AND NEW.deleted_at != OLD.deleted_at
        BEGIN SELECT RAISE(ABORT, 'R17 SYS-044 products reset persistence fault'); END
      ''');
      final lan = LanSyncService(fixture.store);
      try {
        final result = await lan.pullChangesOnly(
          '127.0.0.1',
          port: server.port,
          token: 'R17-SYS044-lan-token',
        );

        expect(result.ok, isFalse);
        expect(requestPaths, <String>['/changes/pull']);
        expect(acknowledgements, isEmpty);
        expect(result.message, contains('reconciliation remains pending'));
        expect(fixture.store.catalog.productById(productId), isNotNull);
        expect(fixture.store.runtime.identity.deviceId, oldIdentity.deviceId);
        expect(fixture.store.runtime.identity.recoveryKey, oldIdentity.recoveryKey);
        expect(
          await LocalDatabaseService.readSecureStringStrict('app_identity_recovery_key_v1'),
          oldIdentity.recoveryKey,
        );
        expect(await _durableIdentityMirrors(fixture), identityMirrorsBefore);
        final completion = await fixture.database.customSelect(
          "SELECT value FROM settings WHERE key = 'lan_sync_wipe_sqlite_completion_v1'",
        ).get();
        expect(completion, isEmpty);
        final durableProductAfter = await _durableProduct(fixture, productId);
        expect(durableProductAfter, durableProductPreimage);
        final receipt = LocalDatabaseService.getSecureString(
          'lan_sync_wipe_completion_receipt_v1',
          );
        expect(receipt, isNotNull);
        expect(jsonDecode(receipt!)['phase'], 'reset_pending');
        expect(jsonDecode(receipt)['commandId'], 'r17-sys044-failure-command');
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER IF EXISTS r17_sys044_abort_products_reset',
        );
      }

      final retry = await lan.pullChangesOnly(
        '127.0.0.1',
        port: server.port,
        token: 'R17-SYS044-lan-token',
      );
      expect(retry.message, 'Device revocation completed and acknowledged.');
      expect(acknowledgements.single['commandId'], 'r17-sys044-failure-command');
      expect(fixture.store.runtime.identity.deviceRole, DeviceRole.standalone);
      final finished = await _durableProduct(fixture, productId);
      expect(finished['deleted_at'], isNotEmpty);
    },
  );
}
