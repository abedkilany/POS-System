import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LAN wipe ACK can precede a failed local reset commit', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    const productId = 'm03-w1-lan-wipe-failure-product';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        code: 'M03-LAN-WIPE-FAILURE',
        name: 'Wipe failure preimage',
        price: 14,
        cost: 5,
        stock: 0,
        category: 'M03 LAN wipe failure',
      ),
    );
    final oldIdentity = fixture.store.runtime.identity;
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_w1_fail_lan_wipe_products
      BEFORE INSERT ON settings
      WHEN NEW.key = 'products_v4'
      BEGIN SELECT RAISE(ABORT, 'injected LAN wipe reset failure'); END;
    ''');
    Map<String, dynamic>? acknowledgement;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/changes/pull') {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"wipeRequired":true}');
      } else if (request.uri.path == '/device-wipe-ack') {
        acknowledgement = jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>;
        request.response.statusCode = HttpStatus.ok;
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).pullChangesOnly(
      '127.0.0.1',
      port: server.port,
      token: 'm03-lan-wipe-failure-token',
    );

    expect(acknowledgement, isNotNull);
    expect(acknowledgement!['deviceId'], oldIdentity.deviceId);
    expect(result.ok, isFalse);
    expect(fixture.store.catalog.products, isEmpty);
    final persistedProduct = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'products_v4'",
    ).getSingle();
    final products = jsonDecode(persistedProduct.read<String>('value'))
        as List<dynamic>;
    expect(products.single['id'], productId);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.standalone);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.localOnly);
  });
}
