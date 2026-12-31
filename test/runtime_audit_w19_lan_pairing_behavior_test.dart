import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/core/sync_unified/lan_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/sync_contracts.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

class _LocalLanStartBoundary extends LanSyncService {
  _LocalLanStartBoundary(
    super.store, {
    this.failStart = false,
    this.failFirstStart = false,
  });

  final bool failStart;
  final bool failFirstStart;
  final List<int> requestedPorts = <int>[];

  @override
  Future<void> startHost({int port = 8787}) async {
    requestedPorts.add(port);
    if (failStart || (failFirstStart && requestedPorts.length == 1)) {
      throw StateError('fixture start failure');
    }
  }
}

Future<({AppStore store, Directory directory, VentioDriftDatabase db})>
    _storeWithRole(DeviceRole role) async {
  final directory = await Directory.systemTemp.createTemp('audit-w19-pair-');
  final db = VentioDriftDatabase(NativeDatabase(File(
      '${directory.path}${Platform.pathSeparator}pairing.sqlite')));
  await db.initializeFoundation();
  await LocalDatabaseService.useSqliteDatabaseForTesting(db);
  final identity = AppIdentity.defaults(
    deviceId: 'DV-W19-PAIR',
    platform: AppPlatformType.web,
  ).copyWith(
    storeId: 'ST-W19-PAIR',
    branchId: 'BR-W19-PAIR',
    deviceId: role == DeviceRole.host ? 'DV-W19-HOST' : 'DV-W19-CLIENT',
    deviceName: 'W19 isolated fixture',
    deviceRole: role,
    syncMode: SyncMode.lanOnly,
    activeSyncTransport: 'lan',
  );
  await LocalDatabaseService.setString(
      'app_identity_v1', jsonEncode(identity.toJson()));
  await LocalDatabaseService.flushPendingWrites();
  final store = AppStore();
  await store.runtime.initialize();
  return (store: store, directory: directory, db: db);
}

void _disposeFixture(AppStore store, Directory directory) {
  addTearDown(() async {
    store.dispose();
    await LocalDatabaseService.flushPendingWrites();
    await LocalDatabaseService.resetForTesting();
    await directory.delete(recursive: true);
  });
}

LanSyncSettings _hostSettings({
  String secret = '',
  DateTime? expiry,
}) =>
    LanSyncSettings(
      host: '127.0.0.1',
      port: 18787,
      autoSyncEnabled: true,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      secret: secret,
      pairingCodeExpiresAt: expiry,
    );

void main() {
  tearDown(() async {
    await LocalDatabaseService.flushPendingWrites();
    LocalDatabaseService.clearInMemoryStoreForTesting();
  });

  test('LAN pairing code generation saves a local code and expiry', () async {
    final fixture = await _storeWithRole(DeviceRole.host);
    var activeStore = fixture.store;
    addTearDown(() async {
      activeStore.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await fixture.directory.delete(recursive: true);
    });
    await _hostSettings().save();
    final boundary = _LocalLanStartBoundary(activeStore);
    final adapter = LanSyncTransportAdapter(
      service: boundary,
      settings: _hostSettings(),
    );
    final before = DateTime.now();

    final result = await adapter.createPairingCode(ttlMinutes: 8);

    final after = DateTime.now();
    final saved = LanSyncSettings.load();
    final rows = await fixture.db.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: <Variable<Object>>[
        Variable<String>(LanSyncSettings.storageKey),
      ],
    ).get();
    expect(result.ok, isTrue);
    expect(
        result.code, matches(RegExp(r'^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$')));
    expect(result.contract?.code, result.code);
    expect(result.contract?.transport, 'lan');
    expect(result.contract?.storeId, 'ST-W19-PAIR');
    expect(result.contract?.branchId, 'BR-W19-PAIR');
    expect(result.contract?.hostDeviceId, 'DV-W19-HOST');
    expect(result.contract?.port, 18787);
    expect(result.contract?.expiresAt, result.expiresAt);
    expect(result.expiresAt, isNotNull);
    expect(result.expiresAt!.isAfter(before), isTrue);
    expect(result.expiresAt!.isBefore(after.add(const Duration(minutes: 9))),
        isTrue);
    expect(saved.secret, result.code);
    expect(saved.pairingCodeExpiresAt, result.expiresAt);
    expect(saved.host, '127.0.0.1');
    expect(saved.isHost, isTrue);
    expect(rows, hasLength(1));
    final stored = jsonDecode(rows.single.read<String>('value'))
        as Map<String, dynamic>;
    expect(stored['secret'], result.code);
    expect(
        stored['pairingCodeExpiresAt'], result.expiresAt!.toIso8601String());
    expect(boundary.requestedPorts, <int>[18787]);

    activeStore.dispose();
    await LocalDatabaseService.flushPendingWrites();
    await LocalDatabaseService.resetForTesting();
    final reopenedDb = VentioDriftDatabase(NativeDatabase(File(
        '${fixture.directory.path}${Platform.pathSeparator}pairing.sqlite')));
    await reopenedDb.initializeFoundation();
    await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDb);
    activeStore = AppStore();
    await activeStore.runtime.initialize();
    final reloaded = LanSyncSettings.load();
    expect(reloaded.secret, result.code);
    expect(reloaded.pairingCodeExpiresAt, result.expiresAt);
    expect(reloaded.setupComplete, isTrue);
    expect(reloaded.isHost, isTrue);
  });

  test('LAN pairing code generation refuses a Client before host start',
      () async {
    final fixture = await _storeWithRole(DeviceRole.client);
    final store = fixture.store;
    _disposeFixture(store, fixture.directory);
    await _hostSettings(secret: 'old-local-secret').save();
    final boundary = _LocalLanStartBoundary(store);
    final adapter = LanSyncTransportAdapter(
      service: boundary,
      settings: _hostSettings(),
    );

    final result = await adapter.createPairingCode();

    expect(result.ok, isFalse);
    expect(result.code, isEmpty);
    expect(result.error.code, UnifiedSyncErrorCode.forbiddenRole);
    expect(boundary.requestedPorts, isEmpty);
    expect(LanSyncSettings.load().secret, 'old-local-secret');
  });

  test('failed local host-start boundary leaves saved pairing config intact',
      () async {
    final fixture = await _storeWithRole(DeviceRole.host);
    final store = fixture.store;
    _disposeFixture(store, fixture.directory);
    final priorExpiry = DateTime.now().add(const Duration(minutes: 3));
    await _hostSettings(
      secret: 'prior-local-code',
      expiry: priorExpiry,
    ).save();
    final boundary = _LocalLanStartBoundary(store, failStart: true);
    final adapter = LanSyncTransportAdapter(
      service: boundary,
      settings: _hostSettings(),
    );

    final result = await adapter.createPairingCode();

    final after = LanSyncSettings.load();
    expect(result.ok, isFalse);
    expect(result.code, isEmpty);
    expect(result.message, contains('fixture start failure'));
    expect(boundary.requestedPorts, <int>[18787]);
    expect(after.secret, 'prior-local-code');
    expect(after.pairingCodeExpiresAt, priorExpiry);
  });

  test('LAN pairing code respects the cached active-device limit boundary',
      () async {
    final fixture = await _storeWithRole(DeviceRole.host);
    final store = fixture.store;
    _disposeFixture(store, fixture.directory);
    final priorExpiry = DateTime.now().add(const Duration(minutes: 4));
    final hostSettings = _hostSettings(
      secret: 'prior-local-code',
      expiry: priorExpiry,
    ).copyWith(
      hostRegistry: <String, HostRegistryDevice>{
        'DV-W19-HOST': const HostRegistryDevice(
          clientDeviceId: 'DV-W19-HOST',
          deviceToken: 'host-token',
          hostDeviceId: 'DV-W19-HOST',
        ),
        'DV-W19-CLIENT-1': const HostRegistryDevice(
          clientDeviceId: 'DV-W19-CLIENT-1',
          deviceToken: 'client-token-1',
          hostDeviceId: 'DV-W19-HOST',
        ),
      },
    );
    await hostSettings.save();
    await LocalDatabaseService.setString(
      AccountAuthCache.key,
      jsonEncode(<String, dynamic>{
        'mode': 'admin',
        'accountId': 'account-w19',
        'storeId': 'ST-W19-PAIR',
        'branchId': 'BR-W19-PAIR',
        'subscriptionStatus': 'active',
        'devicesLimit': 1,
      }),
    );
    final boundary = _LocalLanStartBoundary(store);
    final adapter = LanSyncTransportAdapter(
      service: boundary,
      settings: _hostSettings(),
    );

    final result = await adapter.createPairingCode();

    final after = LanSyncSettings.load();
    expect(result.ok, isFalse);
    expect(result.code, isEmpty);
    expect(result.error.code, UnifiedSyncErrorCode.forbiddenRole);
    expect(result.message, contains('maximum number of devices'));
    expect(boundary.requestedPorts, isEmpty);
    expect(after.secret, 'prior-local-code');
    expect(after.pairingCodeExpiresAt, priorExpiry);
    expect(after.hostRegistry.keys,
        unorderedEquals(<String>['DV-W19-HOST', 'DV-W19-CLIENT-1']));
    expect(after.hostRegistry['DV-W19-CLIENT-1']?.deviceToken,
        'client-token-1');
  });

  test('LAN pairing retry replaces no local code until start boundary succeeds',
      () async {
    final fixture = await _storeWithRole(DeviceRole.host);
    final store = fixture.store;
    _disposeFixture(store, fixture.directory);
    final priorExpiry = DateTime.now().add(const Duration(minutes: 4));
    await _hostSettings(
      secret: 'prior-local-code',
      expiry: priorExpiry,
    ).save();
    final boundary = _LocalLanStartBoundary(store, failFirstStart: true);
    final adapter = LanSyncTransportAdapter(
      service: boundary,
      settings: _hostSettings(),
    );

    final firstAttempt = await adapter.createPairingCode();

    expect(firstAttempt.ok, isFalse);
    expect(firstAttempt.code, isEmpty);
    expect(LanSyncSettings.load().secret, 'prior-local-code');
    expect(LanSyncSettings.load().pairingCodeExpiresAt, priorExpiry);

    final retry = await adapter.createPairingCode();

    final saved = LanSyncSettings.load();
    expect(retry.ok, isTrue);
    expect(retry.code, matches(RegExp(r'^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$')));
    expect(retry.expiresAt, isNotNull);
    expect(saved.secret, retry.code);
    expect(saved.pairingCodeExpiresAt, retry.expiresAt);
    expect(boundary.requestedPorts, <int>[18787, 18787]);
    final rows = await fixture.db.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: <Variable<Object>>[
        Variable<String>(LanSyncSettings.storageKey),
      ],
    ).get();
    expect(rows, hasLength(1));
    final stored = jsonDecode(rows.single.read<String>('value'))
        as Map<String, dynamic>;
    expect(stored['secret'], retry.code);
    expect(stored['pairingCodeExpiresAt'], retry.expiresAt!.toIso8601String());
  });
}
