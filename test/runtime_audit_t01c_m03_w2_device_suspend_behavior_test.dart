import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('suspend and resume persist access state without resetting peer cursor',
      () async {
    final fixture = await M03Fixture.open();
    const clientId = 'm03-w2-suspend-client';
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: clientId,
      transport: 'lan',
      appliedSequence: 17,
      ackSequence: 17,
    );

    await SyncDeviceAccessStore.suspend(clientId);
    expect(SyncDeviceAccessStore.isSuspended(clientId), isTrue);
    final suspendedRows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_suspended_devices_v1'),
      ],
    ).get();
    expect(suspendedRows, hasLength(1));
    expect(suspendedRows.single.read<String>('value'), contains(clientId));

    await SyncDeviceAccessStore.resume(clientId);
    expect(SyncDeviceAccessStore.isSuspended(clientId), isFalse);
    final resumedRows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_suspended_devices_v1'),
      ],
    ).get();
    expect(resumedRows, hasLength(1));
    expect(resumedRows.single.read<String>('value'), isNot(contains(clientId)));

    final peer = SyncDeviceStateStore.loadPeerStates()
        .singleWhere((state) => state.deviceId == clientId);
    expect(peer.lastAckSequence, 17);
    expect(peer.lastAppliedSequence, 17);
  });

  testWidgets('SettingsPage suspend and resume keep the device cursor',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp('m03-w2-suspend-');
    addTearDown(() => directory.delete(recursive: true));
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(
        file: File('${directory.path}/suspend.sqlite'),
      ),
    ))!;
    m03UseWideView(tester);
    const clientId = 'm03-w2-settings-suspend-client';
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      hostRegistry: const <String, HostRegistryDevice>{
        clientId: HostRegistryDevice(
          clientDeviceId: clientId,
          deviceToken: 'm03-w2-settings-token',
          deviceName: 'M03 test client',
        ),
      },
    ).save();
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: clientId,
      transport: 'lan',
      appliedSequence: 23,
      ackSequence: 23,
    );

    await tester.pumpWidget(
      m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();

    await tester.tap(find.text(tr.text('suspend')).first);
    await tester.pumpAndSettle();
    expect(SyncDeviceAccessStore.isSuspended(clientId), isTrue);
    var rows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_suspended_devices_v1'),
      ],
    ).get();
    expect(rows.single.read<String>('value'), contains(clientId));
    expect(find.text(tr.text('resume')), findsOneWidget);

    await tester.tap(find.text(tr.text('resume')));
    await tester.pumpAndSettle();
    expect(SyncDeviceAccessStore.isSuspended(clientId), isFalse);
    rows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_suspended_devices_v1'),
      ],
    ).get();
    expect(rows.single.read<String>('value'), isNot(contains(clientId)));
    final peer = SyncDeviceStateStore.loadPeerStates()
        .singleWhere((state) => state.deviceId == clientId);
    expect(peer.lastAckSequence, 23);
    expect(peer.lastAppliedSequence, 23);
  });

  testWidgets('SettingsPage delete leaves a durable wipe-pending device',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp('m03-w2-delete-');
    addTearDown(() => directory.delete(recursive: true));
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(
        file: File('${directory.path}/delete.sqlite'),
      ),
    ))!;
    m03UseWideView(tester);
    const clientId = 'm03-w2-settings-delete-client';
    const clientToken = 'm03-w2-settings-delete-token';
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      hostRegistry: const <String, HostRegistryDevice>{
        clientId: HostRegistryDevice(
          clientDeviceId: clientId,
          deviceToken: clientToken,
          deviceName: 'M03 delete fixture client',
        ),
      },
    ).save();
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: clientId,
      transport: 'lan',
      appliedSequence: 31,
      ackSequence: 31,
    );

    await tester.pumpWidget(
      m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, tr.text('delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
    await tester.pumpAndSettle();

    expect(SyncDeviceAccessStore.isWipePending(clientId), isTrue);
    final pendingRows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_wipe_pending_devices_v1'),
      ],
    ).get();
    expect(pendingRows.single.read<String>('value'), contains(clientId));
    final tokenRows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_wipe_pending_device_tokens_v1'),
      ],
    ).get();
    expect(tokenRows.single.read<String>('value'), contains(clientToken));
    expect(LanSyncSettings.load().hostRegistry.containsKey(clientId), isTrue);
    expect(find.text(tr.text('permanent_delete')), findsOneWidget);
    final peer = SyncDeviceStateStore.loadPeerStates()
        .singleWhere((state) => state.deviceId == clientId);
    expect(peer.lastAckSequence, 31);
  });

  testWidgets('M03 replaying device delete keeps one wipe-pending identity',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp('m03-w2-delete-retry-');
    addTearDown(() => directory.delete(recursive: true));
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(
        file: File('${directory.path}/delete-retry.sqlite'),
      ),
    ))!;
    m03UseWideView(tester);
    const clientId = 'm03-w2-delete-retry-client';
    const clientToken = 'm03-w2-delete-retry-token';
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      hostRegistry: const <String, HostRegistryDevice>{
        clientId: HostRegistryDevice(
          clientDeviceId: clientId,
          deviceToken: clientToken,
          deviceName: 'M03 retry fixture client',
        ),
      },
    ).save();
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: clientId,
      transport: 'lan',
      appliedSequence: 41,
      ackSequence: 41,
    );

    await tester.pumpWidget(
      m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, tr.text('delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
    await tester.pumpAndSettle();

    // Replay the exact device/token intent after the UI transition. The
    // Settings action reaches this same durable operation.
    await SyncDeviceAccessStore.markWipePending(
      clientId,
      deviceToken: clientToken,
    );
    expect(SyncDeviceAccessStore.wipePendingDeviceIds(), {clientId});
    expect(SyncDeviceAccessStore.wipePendingDeviceTokens(), {
      clientId: clientToken,
    });
    expect(LanSyncSettings.load().hostRegistry.containsKey(clientId), isTrue);
    final peer = SyncDeviceStateStore.loadPeerStates()
        .singleWhere((state) => state.deviceId == clientId);
    expect(peer.lastAckSequence, 41);
  });

  testWidgets('M03 permanent delete clears registry and peer state',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp('m03-w2-delete-cross-');
    addTearDown(() => directory.delete(recursive: true));
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(
        file: File('${directory.path}/delete-cross.sqlite'),
      ),
    ))!;
    m03UseWideView(tester);
    const clientId = 'm03-w2-delete-cross-client';
    const clientToken = 'm03-w2-delete-cross-token';
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      hostRegistry: const <String, HostRegistryDevice>{
        clientId: HostRegistryDevice(
          clientDeviceId: clientId,
          deviceToken: clientToken,
          deviceName: 'M03 cross-module fixture client',
        ),
      },
    ).save();
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: clientId,
      transport: 'lan',
      appliedSequence: 53,
      ackSequence: 53,
    );

    await tester.pumpWidget(
      m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, tr.text('delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(OutlinedButton, tr.text('permanent_delete')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, tr.text('permanent_delete')),
    );
    await tester.pumpAndSettle();

    expect(LanSyncSettings.load().hostRegistry.containsKey(clientId), isFalse);
    expect(LanSyncSettings.load().pairedDevices.containsKey(clientId), isFalse);
    expect(
      SyncDeviceStateStore.loadPeerStates().any((peer) => peer.deviceId == clientId),
      isFalse,
    );
    expect(SyncDeviceAccessStore.wipePendingDeviceIds(), isNot(contains(clientId)));
    expect(SyncDeviceAccessStore.deletedDeviceIds(), contains(clientId));
    expect(
      SyncDeviceAccessStore.deletedDeviceTokens()[clientId],
      clientToken,
    );
    expect(find.text(tr.text('sync_device_permanently_deleted')), findsOneWidget);
  });

  test('M03 wipe-pending token write failure leaves split durable state',
      () async {
    final fixture = await M03Fixture.open();
    const clientId = 'm03-w2-delete-failure-client';
    const clientToken = 'm03-w2-delete-failure-token';
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_fail_wipe_token_insert
      BEFORE INSERT ON settings
      WHEN NEW.key = 'sync_monitoring_wipe_pending_device_tokens_v1'
      BEGIN
        SELECT RAISE(ABORT, 'injected wipe token settings failure');
      END
    ''');

    try {
      await expectLater(
        SyncDeviceAccessStore.markWipePending(
          clientId,
          deviceToken: clientToken,
        ),
        throwsA(anything),
      );
      final pendingRows = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable.withString('sync_monitoring_wipe_pending_devices_v1'),
        ],
      ).get();
      final tokenRows = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable.withString(
              'sync_monitoring_wipe_pending_device_tokens_v1'),
        ],
      ).get();
      expect(pendingRows, hasLength(1));
      expect(pendingRows.single.read<String>('value'), contains(clientId));
      expect(tokenRows, isEmpty);
    } finally {
      await fixture.database.customStatement(
        'DROP TRIGGER IF EXISTS m03_fail_wipe_token_insert',
      );
    }
  });

  testWidgets('M03 replaying suspend keeps one device access state',
      (tester) async {
    final fixture = await M03Fixture.open();
    m03UseWideView(tester);
    const clientId = 'm03-w2-suspend-retry-client';
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      hostRegistry: const <String, HostRegistryDevice>{
        clientId: HostRegistryDevice(
          clientDeviceId: clientId,
          deviceToken: 'm03-w2-suspend-retry-token',
          deviceName: 'M03 suspend retry fixture client',
        ),
      },
    ).save();
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: clientId,
      transport: 'lan',
      appliedSequence: 61,
      ackSequence: 61,
    );

    await tester.pumpWidget(
      m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, tr.text('suspend')));
    await tester.pumpAndSettle();

    await SyncDeviceAccessStore.suspend(clientId);
    expect(SyncDeviceAccessStore.suspendedDeviceIds(), {clientId});
    final row = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_suspended_devices_v1'),
      ],
    ).getSingle();
    expect(row.read<String>('value'), contains(clientId));
    expect(
      SyncDeviceStateStore.loadPeerStates()
          .singleWhere((state) => state.deviceId == clientId)
          .lastAckSequence,
      61,
    );
  });

  testWidgets('M03 overlapping suspend taps keep one durable device state',
      (tester) async {
    final fixture = await M03Fixture.open();
    m03UseWideView(tester);
    const clientId = 'm03-w2-suspend-overlap-client';
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      hostRegistry: const <String, HostRegistryDevice>{
        clientId: HostRegistryDevice(
          clientDeviceId: clientId,
          deviceToken: 'm03-w2-suspend-overlap-token',
          deviceName: 'M03 overlapping suspend fixture client',
        ),
      },
    ).save();
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: clientId,
      transport: 'lan',
      appliedSequence: 73,
      ackSequence: 73,
    );

    await tester.pumpWidget(
      m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();
    final suspendButton =
        find.widgetWithText(OutlinedButton, tr.text('suspend'));
    expect(suspendButton, findsOneWidget);

    final suspendAction =
        tester.widget<OutlinedButton>(suspendButton).onPressed!;
    suspendAction();
    suspendAction();
    await tester.pumpAndSettle();

    expect(SyncDeviceAccessStore.suspendedDeviceIds(), {clientId});
    final row = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_suspended_devices_v1'),
      ],
    ).getSingle();
    expect(row.read<String>('value'), '["$clientId"]');
    final peer = SyncDeviceStateStore.loadPeerStates()
        .singleWhere((state) => state.deviceId == clientId);
    expect(peer.lastAckSequence, 73);
    expect(peer.lastAppliedSequence, 73);
  });

  testWidgets('M03 suspend survives a fresh fixture reopen', (tester) async {
    final directory = await Directory.systemTemp.createTemp('m03-w2-suspend-restart-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/suspend-restart.sqlite');
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(file: file),
    ))!;
    m03UseWideView(tester);
    const clientId = 'm03-w2-suspend-restart-client';
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      hostRegistry: const <String, HostRegistryDevice>{
        clientId: HostRegistryDevice(
          clientDeviceId: clientId,
          deviceToken: 'm03-w2-suspend-restart-token',
          deviceName: 'M03 restart suspend fixture client',
        ),
      },
    ).save();
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: clientId,
      transport: 'lan',
      appliedSequence: 89,
      ackSequence: 89,
    );

    await tester.pumpWidget(
      m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(OutlinedButton, tr.text('suspend')),
    );
    await tester.pumpAndSettle();
    expect(SyncDeviceAccessStore.isSuspended(clientId), isTrue);
    await fixture.close();

    final reopened = (await tester.runAsync(
      () => M03Fixture.open(file: file),
    ))!;
    expect(SyncDeviceAccessStore.isSuspended(clientId), isTrue);
    final row = await reopened.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_suspended_devices_v1'),
      ],
    ).getSingle();
    expect(row.read<String>('value'), '["$clientId"]');
    final peer = SyncDeviceStateStore.loadPeerStates()
        .singleWhere((state) => state.deviceId == clientId);
    expect(peer.lastAckSequence, 89);
    expect(peer.lastAppliedSequence, 89);
  });

  testWidgets('M03 replaying host transfer approval records duplicate queue intent',
      (tester) async {
    final fixture = await M03Fixture.open();
    m03UseWideView(tester);
    const clientId = 'm03-w2-transfer-approval-retry-client';
    await tester.pumpWidget(
      m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();
    final target = find.byWidgetPredicate(
      (widget) => widget is TextField &&
          widget.decoration?.labelText == tr.text('client_device_id_to_approve'),
    );
    await tester.enterText(target, clientId);
    await tester.tap(
      find.widgetWithText(FilledButton, tr.text('approve_host_transfer')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.text('approve')));
    await tester.pumpAndSettle();

    await fixture.store.sync.approveHostTransfer(clientId);
    expect(fixture.store.sync.approvedHostTransferDeviceId, clientId);
    final queuedApprovals = await fixture.database.customSelect(
      "SELECT operation FROM pending_sync_changes "
      "WHERE entity_type = 'host_transfer' AND entity_id = ?",
      variables: <Variable<Object>>[Variable.withString(clientId)],
    ).get();
    expect(queuedApprovals, hasLength(4));
  });

  testWidgets('M03 suspend remote failure leaves local device suspension',
      (tester) async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    m03UseWideView(tester);
    const clientId = 'm03-w2-suspend-remote-failure-client';
    const clientToken = 'm03-w2-suspend-remote-failure-token';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requestSeen = Completer<void>();
    final requests = <Map<String, dynamic>>[];
    final responseCodes = <int>[];
    server.listen((request) async {
      if (request.uri.path == '/api/sync/device-suspend') {
        requests.add(jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>);
        request.response.statusCode = HttpStatus.serviceUnavailable;
        request.response.write('fixture direct control failure');
        responseCodes.add(request.response.statusCode);
        await request.response.close();
        if (!requestSeen.isCompleted) requestSeen.complete();
        return;
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.write('{}');
      await request.response.close();
    });
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      jsonEncode({'accountToken': 'm03-w2-control-token'}),
    );
    await VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'http://127.0.0.1:${server.port}',
    ).save();
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      hostRegistry: const <String, HostRegistryDevice>{
        clientId: HostRegistryDevice(
          clientDeviceId: clientId,
          deviceToken: clientToken,
          deviceName: 'M03 remote failure fixture client',
        ),
      },
    ).save();

    await tester.pumpWidget(
      m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('suspend')).first);
    await tester.runAsync(
      () => requestSeen.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();

    expect(requests, hasLength(1));
    expect(responseCodes, <int>[HttpStatus.serviceUnavailable]);
    expect(requests.single, {
      'storeId': fixture.store.runtime.identity.storeId,
      'branchId': fixture.store.runtime.identity.branchId,
      'deviceId': clientId,
      'suspended': true,
    });
    expect(SyncDeviceAccessStore.isSuspended(clientId), isTrue);
    final rows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_suspended_devices_v1'),
      ],
    ).getSingle();
    expect(rows.read<String>('value'), contains(clientId));
  });
}
