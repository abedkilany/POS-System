import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Settings suppresses a second LAN pairing claim while the first claim is pending',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      ))!;
      addTearDown(fixture.close);
      final initialIdentity = fixture.store.runtime.identity;
      final snapshot = await fixture.store.recovery.exportUnifiedSnapshotEnvelope(
        kind: 'full_store',
      );
      final chunks = snapshot['snapshotChunks'] as List<dynamic>;
      final requestStarted = Completer<void>();
      final releaseClaim = Completer<void>();
      var claimCount = 0;
      var manifestCount = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        if (request.uri.path == '/pairing/claim') {
          claimCount += 1;
          await utf8.decoder.bind(request).join();
          if (!requestStarted.isCompleted) requestStarted.complete();
          await releaseClaim.future;
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': initialIdentity.storeId,
            'branchId': initialIdentity.branchId,
            'hostDeviceId': initialIdentity.hostDeviceId,
            'deviceId': initialIdentity.deviceId,
            'deviceToken': 'm03-w1-pending-claim-token',
          }));
        } else if (request.uri.path == '/snapshot/manifest') {
          manifestCount += 1;
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'snapshotManifest': snapshot['snapshotManifest'],
            'totalChunks': snapshot['totalChunks'],
            'snapshotFormat': snapshot['snapshotFormat'],
            'snapshotVersion': snapshot['snapshotVersion'],
            'snapshotKind': snapshot['snapshotKind'],
            'syncGeneratedAt': snapshot['syncGeneratedAt'],
            'syncGeneratedSequence': snapshot['syncGeneratedSequence'],
            'snapshotGeneration': snapshot['snapshotGeneration'],
            'hostSnapshotGeneration': snapshot['hostSnapshotGeneration'],
            'restoreCommandId': snapshot['restoreCommandId'],
            'hostRestoreCommandId': snapshot['hostRestoreCommandId'],
          }));
        } else if (request.uri.path == '/snapshot/chunk') {
          final ordinal = int.parse(request.uri.queryParameters['ordinal']!);
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'chunk': chunks[ordinal],
            'ordinal': ordinal,
            'totalChunks': chunks.length,
          }));
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      m03UseWideView(tester);
      await tester.pumpWidget(m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ExpansionTile, tr.text('lan_sync')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(OutlinedButton, tr.text('connect_to_store')),
      );
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      final fields = find.descendant(of: dialog, matching: find.byType(TextField));
      await tester.enterText(fields.at(0), '127.0.0.1');
      await tester.enterText(fields.at(1), server.port.toString());
      await tester.enterText(fields.at(2), 'M03-PENDING-PAIR-01');
      final save = find.widgetWithText(FilledButton, tr.text('save'));
      await tester.tap(save);
      await tester.pump();
      await tester.runAsync(
        () => requestStarted.future.timeout(const Duration(seconds: 5)),
      );

      expect(claimCount, 1);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.tap(save);
      await tester.pump();
      expect(claimCount, 1);

      releaseClaim.complete();
      await tester.pumpAndSettle();
      expect(claimCount, 1);
      expect(manifestCount, 1);
      expect(fixture.store.runtime.identity.deviceToken,
          'm03-w1-pending-claim-token');
      expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
    },
  );
}
