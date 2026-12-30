import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('replaying Settings host-transfer request keeps one intent', (
    tester,
  ) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(
      tester,
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'r17-settings-transfer-replay',
    ).save();

    await tester.pumpWidget(
      m03App(
        SettingsPage(
      store: fixture.store,
      onLocaleChanged: (_) {},
      onThemeModeChanged: (_) {},
      themeMode: ThemeMode.light,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')).first);
    await tester.pumpAndSettle();
    final request = find.text(tr.text('request_to_become_host'));
    expect(request, findsOneWidget);

    await tester.tap(request);
    await tester.pumpAndSettle();
    await tester.tap(request);
    await tester.pumpAndSettle();

    final transferChanges = fixture.store.sync.pendingChanges
        .where(
          (change) =>
            change.entityType == 'host_transfer' &&
              change.operation == 'request',
        )
        .toList(growable: false);
    expect(transferChanges, hasLength(1));
    expect(transferChanges.map((change) => change.id).toSet(), hasLength(1));
    final requestIds = transferChanges
        .map((change) => change.payload['requestId']?.toString())
        .toSet();
    expect(requestIds, hasLength(1));
    expect(requestIds.single, isNotEmpty);
    expect(
      transferChanges.every(
        (change) =>
          change.payload['reason'] ==
            tr.text('user_requested_host_role_reason'),
      ),
      isTrue,
    );
    final matchingQueueItems = fixture.store.sync.pendingQueue
        .where(
          (item) => transferChanges.any((change) => change.id == item.changeId),
        )
        .toList(growable: false);
    expect(matchingQueueItems, hasLength(1));

    final durableEvents = await fixture.database
        .customSelect(
      "SELECT id FROM sync_events WHERE entity_type = 'host_transfer' AND operation = 'request' ORDER BY id",
        )
        .get();
    final durableTransferQueue = await fixture.database
        .customSelect(
          "SELECT change_id FROM sync_queue WHERE status = 'pending'",
        )
        .get();

    expect(durableEvents, hasLength(1));
    expect(durableTransferQueue, hasLength(1));
  });
}
