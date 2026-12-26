import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/sync_setup_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'overlapping Direct Setup taps issue only one pending claim',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.localOnly,
        ),
      ))!;
      final identityBefore = fixture.store.runtime.identity.toJson();
      final persistedIdentityBefore =
          LocalDatabaseService.getString('app_identity_v1');
      const priorDirect = DirectSyncSettings(
        apiBaseUrl: 'https://prior-direct.example',
        peerDeviceId: '',
        setupComplete: false,
        stunServer: 'stun:prior.example:3478',
      );
      await priorDirect.save();
      final persistedDirectBefore =
          LocalDatabaseService.getString(DirectSyncSettings.storageKey);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final claimEntered = Completer<void>();
      final releaseClaim = Completer<void>();
      addTearDown(() {
        if (!releaseClaim.isCompleted) releaseClaim.complete();
      });
      var claimCount = 0;
      var snapshotRelayCount = 0;
      server.listen((request) async {
        if (request.uri.path == '/api/sync/pairing/claim') {
          claimCount += 1;
          await utf8.decoder.bind(request).join();
          if (!claimEntered.isCompleted) claimEntered.complete();
          await releaseClaim.future;
          request.response.statusCode = HttpStatus.badRequest;
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"error":"invalid one-time code"}');
        } else if (request.uri.path == '/api/sync/realtime') {
          snapshotRelayCount += 1;
          request.response.statusCode = HttpStatus.notFound;
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      ).save();
      m03UseWideView(tester);
      await tester.pumpWidget(
        m03App(SyncSetupPage(store: fixture.store, onDone: () async {})),
      );
      await tester.pump();
      final tr = AppLocalizations.of(tester.element(find.byType(SyncSetupPage)));
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == tr.text('direct_pairing_code'),
        ),
        'M03-W1-DIRECT-CONCURRENT-CLAIM',
      );
      final connectButton =
          find.widgetWithText(FilledButton, tr.text('connect_to_store'));
      await tester.tap(connectButton);
      await tester.pump();
      await tester.runAsync(() => claimEntered.future);
      expect(tester.widget<FilledButton>(connectButton).onPressed, isNull);
      await tester.tap(connectButton);
      await tester.pump();
      expect(claimCount, 1);
      expect(snapshotRelayCount, 0);

      releaseClaim.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(claimCount, 1);
      expect(snapshotRelayCount, 0);
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(
        LocalDatabaseService.getString('app_identity_v1'),
        persistedIdentityBefore,
      );
      expect(DirectSyncSettings.load().toJson(), priorDirect.toJson());
      expect(
        LocalDatabaseService.getString(DirectSyncSettings.storageKey),
        persistedDirectBefore,
      );
    },
  );
}
