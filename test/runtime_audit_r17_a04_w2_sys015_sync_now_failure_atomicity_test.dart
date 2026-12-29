import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('R17 SYS-015 Sync now failure preserves durable pending preimage',
      (tester) async {
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      ),
    ))!;
    addTearDown(fixture.close);
    m03UseWideView(tester);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requestHandled = Completer<void>();
    final paths = <String>[];
    server.listen((request) async {
      paths.add(request.uri.path);
      expect(request.headers.value('x-device-token'),
          'r17-w2-sync-failure-token');
      request.response.statusCode = HttpStatus.serviceUnavailable;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'error': 'fixture Host rejected pull'}));
      await request.response.close();
      if (!requestHandled.isCompleted) requestHandled.complete();
    });

    final cursor = DateTime.utc(2026, 8, 5, 12);
    await LanSyncSettings(
      host: '127.0.0.1',
      port: server.port,
      autoSyncEnabled: false,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'r17-w2-sync-failure-token',
      lastPullCursor: cursor,
    ).save();
    const localProductId = 'r17-sync-failed-pull-local-product';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: localProductId,
        name: 'R17 pending local value',
        code: 'R17-SYNC-FAILED-PULL',
        price: 9,
        cost: 3,
        stock: 1,
        category: 'M03',
      ),
    );
    final pendingChangeIds =
        fixture.store.sync.pendingChanges.map((change) => change.id).toList();
    final pendingQueueIds =
        fixture.store.sync.pendingQueue.map((item) => item.id).toList();
    final durableEventsBefore = await fixture.database.customSelect(
      'SELECT id FROM sync_events ORDER BY sequence',
    ).get();
    final durableQueueBefore = await fixture.database.customSelect(
      'SELECT id FROM sync_queue ORDER BY id',
    ).get();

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
    final syncNow = find.widgetWithText(FilledButton, tr.text('sync_now'));
    expect(tester.widget<FilledButton>(syncNow).onPressed, isNotNull);
    await tester.tap(syncNow);
    await tester.runAsync(
      () => requestHandled.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();

    expect(paths, <String>['/changes/pull']);
    expect(find.textContaining('503'), findsOneWidget);
    expect(find.textContaining(tr.text('sync_completed')), findsNothing);
    expect(LanSyncSettings.load().lastPullCursor, cursor);
    expect(
      fixture.store.sync.pendingChanges.map((change) => change.id).toList(),
      pendingChangeIds,
    );
    expect(
      fixture.store.sync.pendingQueue.map((item) => item.id).toList(),
      pendingQueueIds,
    );
    final durableProduct = await fixture.database.customSelect(
      'SELECT name FROM products WHERE id = ?',
      variables: const <Variable<Object>>[
        Variable.withString(localProductId),
      ],
    ).getSingle();
    expect(durableProduct.read<String>('name'), 'R17 pending local value');
    final durableEventsAfter = await fixture.database.customSelect(
      'SELECT id FROM sync_events ORDER BY sequence',
    ).get();
    final durableQueueAfter = await fixture.database.customSelect(
      'SELECT id FROM sync_queue ORDER BY id',
    ).get();
    expect(
      durableEventsAfter.map((row) => row.read<String>('id')).toList(),
      durableEventsBefore.map((row) => row.read<String>('id')).toList(),
    );
    expect(
      durableQueueAfter.map((row) => row.read<String>('id')).toList(),
      durableQueueBefore.map((row) => row.read<String>('id')).toList(),
    );
    expect(
      fixture.store.catalog.allProductsForDiagnostics
          .singleWhere((product) => product.id == localProductId)
          .name,
      'R17 pending local value',
    );
    final storedProducts = await fixture.database
        .customSelect(
          "SELECT value FROM local_key_values WHERE key = 'products_v4'",
        )
        .getSingle();
    final durableProducts =
        (jsonDecode(storedProducts.read<String>('value')) as List).cast<Map>();
    expect(
      durableProducts.singleWhere((row) => row['id'] == localProductId)['name'],
      'R17 pending local value',
    );
  });
}
