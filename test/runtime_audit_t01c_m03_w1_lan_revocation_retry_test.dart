import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replayed LAN wipe command acknowledges each reset identity', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-lan-wipe-retry-product',
        code: 'M03-LAN-WIPE-RETRY',
        name: 'Wipe retry preimage',
        price: 14,
        cost: 5,
        stock: 0,
        category: 'M03 LAN wipe retry',
      ),
    );
    final initialDeviceId = fixture.store.runtime.identity.deviceId;
    final acknowledgements = <Map<String, dynamic>>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/changes/pull') {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"wipeRequired":true}');
      } else if (request.uri.path == '/device-wipe-ack') {
        acknowledgements.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        request.response.statusCode = HttpStatus.ok;
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
    final service = LanSyncService(fixture.store);

    final first = await service.pullChangesOnly(
      '127.0.0.1',
      port: server.port,
      token: 'm03-lan-wipe-retry-token',
    );
    final firstResetDeviceId = fixture.store.runtime.identity.deviceId;
    final second = await service.pullChangesOnly(
      '127.0.0.1',
      port: server.port,
      token: 'm03-lan-wipe-retry-token',
    );

    expect(first.ok, isFalse);
    expect(second.ok, isFalse);
    expect(acknowledgements, hasLength(2));
    expect(acknowledgements.first['deviceId'], initialDeviceId);
    expect(acknowledgements.last['deviceId'], firstResetDeviceId);
    expect(fixture.store.runtime.identity.deviceId, isNot(firstResetDeviceId));
    expect(fixture.store.catalog.products, isEmpty);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.standalone);
  });
}
