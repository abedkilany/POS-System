import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping LAN wipe commands both settle on an empty standalone store',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-lan-wipe-concurrency-product',
        code: 'M03-LAN-WIPE-CONCURRENCY',
        name: 'Wipe concurrency preimage',
        price: 11,
        cost: 4,
        stock: 0,
        category: 'M03 LAN wipe concurrency',
      ),
    );
    final originalDeviceId = fixture.store.runtime.identity.deviceId;
    var pullCount = 0;
    final bothPullsEntered = Completer<void>();
    final releasePulls = Completer<void>();
    final acknowledgements = <Map<String, dynamic>>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/changes/pull') {
        pullCount += 1;
        if (pullCount == 2 && !bothPullsEntered.isCompleted) {
          bothPullsEntered.complete();
        }
        await releasePulls.future;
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
    final first = service.pullChangesOnly(
      '127.0.0.1',
      port: server.port,
      token: 'm03-lan-wipe-concurrency-token',
    );
    final second = service.pullChangesOnly(
      '127.0.0.1',
      port: server.port,
      token: 'm03-lan-wipe-concurrency-token',
    );
    await bothPullsEntered.future;
    releasePulls.complete();
    final results = await Future.wait(<Future<LanSyncResult>>[first, second]);

    expect(results, hasLength(2));
    expect(results.every((result) => !result.ok), isTrue);
    expect(pullCount, 2);
    expect(acknowledgements, hasLength(2));
    expect(acknowledgements.every((ack) => ack['deviceId'] == originalDeviceId),
        isTrue);
    expect(fixture.store.runtime.identity.deviceId, isNot(originalDeviceId));
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.standalone);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.localOnly);
    expect(fixture.store.catalog.products, isEmpty);
    expect(fixture.store.sync.queue, isEmpty);
  });
}
