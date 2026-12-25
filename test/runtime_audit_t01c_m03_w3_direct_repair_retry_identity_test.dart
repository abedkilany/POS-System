import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 Host repairs selected legacy Direct device links',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(
        tester,
        role: DeviceRole.host,
      );
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/sync/devices/repair-host-links');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['storeId'], fixture.store.runtime.identity.storeId);
        expect(body['branchId'], fixture.store.runtime.identity.branchId);
        expect(body['hostDeviceId'], fixture.store.sync.deviceId);
        expect(
          body['clientDeviceIds'],
          <String>['m03-selected-legacy-client'],
        );
        return http.Response(
          '{"ok":true,"checked":2,"repaired":1}',
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = DirectControlPlaneService(fixture.store, client: client);

      final result = await service.repairLegacyDirectDeviceLinks(
        const VpsControlPlaneSettings(
          enabled: true,
          apiBaseUrl: 'https://m03-direct.example.test',
        ),
        clientDeviceIds: const <String>{'m03-selected-legacy-client'},
      );

      expect(requests, 1);
      expect(result.ok, isTrue);
      expect(result.message, 'Direct device links checked: 2, repaired: 1.');
      client.close();
    },
  );

  testWidgets(
    'M03 failed Direct legacy-link repair leaves local SQLite unchanged',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(
        tester,
        role: DeviceRole.host,
      );
      final beforeRows = await fixture.database.customSelect(
        'SELECT key, value FROM local_key_values ORDER BY key',
      ).get();
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/sync/devices/repair-host-links');
        return http.Response(
          '{"ok":false,"error":"M03 repair endpoint unavailable"}',
          503,
        );
      });
      final service = DirectControlPlaneService(fixture.store, client: client);

      final result = await service.repairLegacyDirectDeviceLinks(
        const VpsControlPlaneSettings(
          enabled: true,
          apiBaseUrl: 'https://m03-direct.example.test',
        ),
        clientDeviceIds: const <String>{'m03-repair-client'},
      );

      final afterRows = await fixture.database.customSelect(
        'SELECT key, value FROM local_key_values ORDER BY key',
      ).get();
      expect(requests, 1);
      expect(result.ok, isFalse);
      expect(result.message, contains('503'));
      expect(
        afterRows.map((row) => row.data).toList(),
        beforeRows.map((row) => row.data).toList(),
      );
      client.close();
    },
  );

  testWidgets(
    'M03 empty legacy-link repair set is a no-op before transport',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(
        tester,
        role: DeviceRole.host,
      );
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response('{"ok":true}', 200);
      });
      final service = DirectControlPlaneService(fixture.store, client: client);

      final result = await service.repairLegacyDirectDeviceLinks(
        const VpsControlPlaneSettings(
          enabled: true,
          apiBaseUrl: 'https://m03-direct.example.test',
        ),
        clientDeviceIds: <String>{' ', fixture.store.sync.deviceId},
      );

      expect(result.ok, isTrue);
      expect(result.message, 'No legacy Direct device links need repair.');
      expect(requests, 0);
      client.close();
    },
  );

  testWidgets(
    'M03 overlapping Direct legacy-link repairs preserve both requests',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(
        tester,
        role: DeviceRole.host,
      );
      final bothRequests = Completer<void>();
      final bodies = <String>[];
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/sync/devices/repair-host-links');
        bodies.add(request.body);
        if (bodies.length == 2) bothRequests.complete();
        await bothRequests.future;
        return http.Response(
          '{"ok":true,"checked":1,"repaired":1}',
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = DirectControlPlaneService(fixture.store, client: client);
      const settings = VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://m03-direct.example.test',
      );

      final results = await Future.wait<DirectSyncResult>([
        service.repairLegacyDirectDeviceLinks(
          settings,
          clientDeviceIds: const <String>{'m03-repair-client-a'},
        ),
        service.repairLegacyDirectDeviceLinks(
          settings,
          clientDeviceIds: const <String>{'m03-repair-client-b'},
        ),
      ]);

      expect(results, everyElement(predicate<DirectSyncResult>((r) => r.ok)));
      expect(bodies, hasLength(2));
      final payloads = bodies
          .map((body) => jsonDecode(body) as Map<String, dynamic>)
          .toList(growable: false);
      expect(
        payloads
            .map((body) => (body['clientDeviceIds'] as List<dynamic>).single)
            .toSet(),
        <String>{'m03-repair-client-a', 'm03-repair-client-b'},
      );
      expect(
        payloads.map((body) => body['hostDeviceId']).toSet(),
        <String>{fixture.store.sync.deviceId},
      );
      client.close();
    },
  );

  testWidgets(
    'M03 replayed Direct legacy-link repair sends the same client IDs',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(
        tester,
        role: DeviceRole.host,
      );
      final bodies = <String>[];
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/sync/devices/repair-host-links');
        bodies.add(request.body);
        return http.Response(
          '{"ok":true,"checked":1,"repaired":1}',
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = DirectControlPlaneService(fixture.store, client: client);
      const settings = VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://m03-direct.example.test',
      );
      const clientIds = <String>{'m03-repair-client'};

      final first = await service.repairLegacyDirectDeviceLinks(
        settings,
        clientDeviceIds: clientIds,
      );
      final replay = await service.repairLegacyDirectDeviceLinks(
        settings,
        clientDeviceIds: clientIds,
      );

      expect(first.ok, isTrue);
      expect(replay.ok, isTrue);
      expect(bodies, hasLength(2));
      expect(bodies[0], bodies[1]);
      final requestBody = jsonDecode(bodies.single) as Map<String, dynamic>;
      expect(requestBody['clientDeviceIds'], <String>['m03-repair-client']);
      expect(requestBody['hostDeviceId'], fixture.store.sync.deviceId);
      client.close();
    },
  );
}
