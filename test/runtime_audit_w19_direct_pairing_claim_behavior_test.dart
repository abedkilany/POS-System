import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_peer_pairing_service.dart';
import 'package:ventio/core/services/direct_device_identity.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

Future<({AppStore store, Directory directory, VentioDriftDatabase db})>
    _clientFixture() async {
  final directory = await Directory.systemTemp.createTemp('audit-w19-claim-');
  final db = VentioDriftDatabase(NativeDatabase(File(
      '${directory.path}${Platform.pathSeparator}claim.sqlite')));
  await db.initializeFoundation();
  await LocalDatabaseService.useSqliteDatabaseForTesting(db);
  final identity = AppIdentity.defaults(
    deviceId: 'DV-W19-CLAIM-CLIENT',
    platform: AppPlatformType.web,
  ).copyWith(
    storeId: 'ST-W19-CLAIM',
    branchId: 'BR-W19-CLAIM',
    deviceId: 'DV-W19-CLAIM-CLIENT',
    deviceName: 'W19 pairing claim client',
    deviceRole: DeviceRole.client,
    syncMode: SyncMode.directOnly,
    activeSyncTransport: 'direct',
    hostDeviceId: 'DV-W19-EXPECTED-HOST',
    deviceToken: 'prior-device-token',
    recoveryKey: 'W19-CLAIM-RECOVERY-KEY',
  );
  await LocalDatabaseService.setString(
      'app_identity_v1', jsonEncode(identity.toJson()));
  await LocalDatabaseService.flushPendingWrites();
  final store = AppStore();
  await store.runtime.initialize();
  return (store: store, directory: directory, db: db);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  late Map<String, String> secureValues;

  setUp(() {
    secureValues = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
      final key = call.arguments['key'] as String? ?? '';
      switch (call.method) {
        case 'read':
          return secureValues[key];
        case 'write':
          secureValues[key] = call.arguments['value'] as String? ?? '';
          return null;
        case 'delete':
          secureValues.remove(key);
          return null;
        case 'containsKey':
          return secureValues.containsKey(key);
        case 'readAll':
          return secureValues;
        case 'deleteAll':
          secureValues.clear();
          return null;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
  });

  test('same-store Direct claim updates client identity and provisional settings',
      () async {
    final fixture = await _clientFixture();
    var activeStore = fixture.store;
    addTearDown(() async {
      activeStore.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await fixture.directory.delete(recursive: true);
    });
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'ok': true,
          'storeId': 'ST-W19-CLAIM',
          'branchId': 'BR-W19-CLAIM',
          'hostDeviceId': 'DV-W19-EXPECTED-HOST',
          'deviceToken': 'new-client-device-token',
        }),
        200,
      );
    });
    final pairing = DirectPeerPairingService(activeStore, client: client);

    final result = await pairing.claimPairingCode(
      const DirectSyncSettings(
        apiBaseUrl: 'https://coordination.example.invalid',
        peerDeviceId: '',
      ),
      '  fixture-pairing-code  ',
    );

    expect(captured, isNotNull);
    final request = jsonDecode(captured!.body) as Map<String, dynamic>;
    expect(captured!.method, 'POST');
    expect(captured!.url.path, '/api/sync/pairing/claim');
    expect(request['code'], 'fixture-pairing-code');
    expect(request['deviceId'], 'DV-W19-CLAIM-CLIENT');
    expect(result.ok, isTrue);
    expect(result.identity?.storeId, 'ST-W19-CLAIM');
    expect(result.identity?.branchId, 'BR-W19-CLAIM');
    expect(result.identity?.hostDeviceId, 'DV-W19-EXPECTED-HOST');
    expect(result.identity?.deviceRole, DeviceRole.client);
    expect(result.identity?.activeSyncTransportNormalized, 'direct');
    expect(result.identity?.deviceToken, 'new-client-device-token');

    final savedIdentity = jsonDecode(
            LocalDatabaseService.getString('app_identity_v1')!)
        as Map<String, dynamic>;
    final settings = DirectSyncSettings.load();
    expect(savedIdentity['hostDeviceId'], 'DV-W19-EXPECTED-HOST');
    expect(settings.apiBaseUrl, 'https://coordination.example.invalid');
    expect(settings.peerDeviceId, 'DV-W19-EXPECTED-HOST');
    expect(settings.setupComplete, isFalse);
    final rows = await fixture.db.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: <Variable<Object>>[
        Variable<String>(DirectSyncSettings.storageKey),
      ],
    ).get();
    expect(rows, hasLength(1));
    expect(
      DirectSyncSettings.fromJson(
          jsonDecode(rows.single.read<String>('value')) as Map<String, dynamic>)
          .peerDeviceId,
      'DV-W19-EXPECTED-HOST',
    );

    activeStore.dispose();
    await LocalDatabaseService.flushPendingWrites();
    await LocalDatabaseService.resetForTesting();
    final reopenedDb = VentioDriftDatabase(NativeDatabase(File(
        '${fixture.directory.path}${Platform.pathSeparator}claim.sqlite')));
    await reopenedDb.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDb);
    activeStore = AppStore();
    await activeStore.runtime.initialize();
    expect(activeStore.runtime.identity.storeId, 'ST-W19-CLAIM');
    expect(activeStore.runtime.identity.branchId, 'BR-W19-CLAIM');
    expect(activeStore.runtime.identity.hostDeviceId, 'DV-W19-EXPECTED-HOST');
    expect(activeStore.runtime.identity.deviceToken, 'new-client-device-token');
    expect(activeStore.runtime.identity.activeSyncTransportNormalized, 'direct');
    final reloadedSettings = DirectSyncSettings.load();
    expect(reloadedSettings.peerDeviceId, 'DV-W19-EXPECTED-HOST');
    expect(reloadedSettings.setupComplete, isFalse);
  });

  test('foreign-store Direct claim leaves client identity and settings unchanged',
      () async {
    final fixture = await _clientFixture();
    addTearDown(() async {
      fixture.store.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await fixture.directory.delete(recursive: true);
    });
    await const DirectSyncSettings(
      apiBaseUrl: 'https://prior-coordination.example.invalid',
      peerDeviceId: 'DV-W19-OLD-HOST',
      setupComplete: false,
    ).save();
    final identityBefore = LocalDatabaseService.getString('app_identity_v1');
    final settingsBefore =
        LocalDatabaseService.getString(DirectSyncSettings.storageKey);
    final pairing = DirectPeerPairingService(
      fixture.store,
      client: MockClient((request) async => http.Response(
            jsonEncode(<String, dynamic>{
              'ok': true,
              'storeId': 'ST-FOREIGN-W19',
              'branchId': 'BR-W19-CLAIM',
              'hostDeviceId': 'DV-W19-EXPECTED-HOST',
              'deviceToken': 'foreign-token',
            }),
            200,
          )),
    );

    final result = await pairing.claimPairingCode(
      const DirectSyncSettings(
        apiBaseUrl: 'https://coordination.example.invalid',
        peerDeviceId: '',
      ),
      'fixture-pairing-code',
    );

    expect(result.ok, isFalse);
    expect(result.message, contains('different Store'));
    expect(fixture.store.runtime.identity.storeId, 'ST-W19-CLAIM');
    expect(LocalDatabaseService.getString('app_identity_v1'), identityBefore);
    expect(
        LocalDatabaseService.getString(DirectSyncSettings.storageKey),
        settingsBefore);
  });

  test('concurrent same-store Direct claims converge on one local pairing state',
      () async {
    final fixture = await _clientFixture();
    addTearDown(() async {
      fixture.store.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await fixture.directory.delete(recursive: true);
    });
    await DirectDeviceIdentity.loadOrCreate();
    final bothRequests = Completer<void>();
    final releaseResponses = Completer<void>();
    var requestCount = 0;
    final pairing = DirectPeerPairingService(
      fixture.store,
      client: MockClient((request) async {
        requestCount += 1;
        if (requestCount == 2 && !bothRequests.isCompleted) {
          bothRequests.complete();
        }
        await releaseResponses.future;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'ok': true,
            'storeId': 'ST-W19-CLAIM',
            'branchId': 'BR-W19-CLAIM',
            'hostDeviceId': 'DV-W19-EXPECTED-HOST',
            'deviceToken': 'new-client-device-token',
          }),
          200,
        );
      }),
    );
    const settings = DirectSyncSettings(
      apiBaseUrl: 'https://coordination.example.invalid',
      peerDeviceId: '',
    );

    final first = pairing.claimPairingCode(settings, 'fixture-pairing-code');
    final second = pairing.claimPairingCode(settings, 'fixture-pairing-code');
    await bothRequests.future;
    releaseResponses.complete();
    final results = await Future.wait(<Future<DirectPairingClaimResult>>[
      first,
      second,
    ]);

    expect(requestCount, 2);
    expect(results.every((result) => result.ok), isTrue);
    expect(fixture.store.runtime.identity.storeId, 'ST-W19-CLAIM');
    expect(fixture.store.runtime.identity.hostDeviceId, 'DV-W19-EXPECTED-HOST');
    expect(fixture.store.runtime.identity.deviceToken, 'new-client-device-token');
    final directSettings = DirectSyncSettings.load();
    expect(directSettings.peerDeviceId, 'DV-W19-EXPECTED-HOST');
    expect(directSettings.setupComplete, isFalse);
    final rows = await fixture.db.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: <Variable<Object>>[
        Variable<String>(DirectSyncSettings.storageKey),
      ],
    ).get();
    expect(rows, hasLength(1));
    expect(
      DirectSyncSettings.fromJson(
          jsonDecode(rows.single.read<String>('value')) as Map<String, dynamic>)
          .peerDeviceId,
      'DV-W19-EXPECTED-HOST',
    );
  });
}
