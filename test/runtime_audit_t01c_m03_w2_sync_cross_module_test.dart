import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M03 Sync now applies a pulled Host customer to the client store',
      (tester) async {
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      ),
    ))!;
    m03UseWideView(tester);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    const customerId = 'm03-w2-sync-cross-customer';
    final now = DateTime.utc(2026, 8, 5, 12);
    final identity = fixture.store.runtime.identity;
    final hostEvent = SyncChange(
      id: 'm03-w2-sync-cross-event',
      entityType: 'customer',
      entityId: customerId,
      operation: 'create',
      deviceId: identity.hostDeviceId,
      storeId: identity.storeId,
      branchId: identity.branchId,
      storeEpoch: identity.storeEpoch,
      sequence: 1,
      createdAt: now,
      payload: <String, dynamic>{
        'id': customerId,
        'name': 'M03 Sync cross-module customer',
        'phone': '5550103',
        'address': 'M03 isolated fixture',
        'createdAt': now.toIso8601String(),
        'updatedAt': now.toIso8601String(),
        'storeId': identity.storeId,
        'branchId': identity.branchId,
        'version': 1,
      },
    );
    final pullFinished = Completer<void>();
    server.listen((request) async {
      if (request.uri.path == '/changes/pull') {
        request.response.statusCode = HttpStatus.ok;
        request.response.write(jsonEncode({
          'changes': [hostEvent.toJson()],
        }));
        await request.response.close();
        if (!pullFinished.isCompleted) pullFinished.complete();
        return;
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.write('healthy');
      await request.response.close();
    });
    await LanSyncSettings(
      host: '127.0.0.1',
      port: server.port,
      autoSyncEnabled: false,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'm03-w2-sync-cross-token',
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
    await tester.tap(
      find.widgetWithText(FilledButton, tr.text('sync_now')),
    );
    await tester.runAsync(
      () => pullFinished.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();

    final customer = fixture.store.commerce.customers
        .singleWhere((item) => item.id == customerId);
    expect(customer.name, 'M03 Sync cross-module customer');
    expect(customer.phone, '5550103');
    expect(
      SyncDeviceStateStore.lastAppliedSequenceForTransport(identity, 'lan'),
      1,
    );
  });
}
