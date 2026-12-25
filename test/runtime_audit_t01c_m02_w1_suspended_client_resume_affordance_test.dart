import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/security/login_gate_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-SEC-014-P-01 unauthenticated suspended client sees resume status action',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.logout();
      final clientIdentity = store.runtime.identity.copyWith(
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.localOnly,
        activeSyncTransport: '',
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(clientIdentity.toJson()),
      );
      await store.runtime.reloadAllAfterDatabaseChange();
      await ClientSuspensionStateStore.markSuspended(
        reason: 'M02-W1 suspended-client affordance witness',
      );
      addTearDown(ClientSuspensionStateStore.clear);

      expect(store.runtime.identity.isClient, isTrue);
      expect(store.runtime.isSuspendedByHost, isTrue);
      expect(store.security.activeUser, isNull);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: LoginGatePage(
          store: store,
          child: const SizedBox.shrink(),
          onLocaleChanged: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      final labels = AppLocalizations.of(
        tester.element(find.byType(LoginGatePage)),
      );
      expect(find.text(labels.text('client_suspended_by_host')), findsOneWidget);
      expect(find.text(labels.text('check_resume_status')), findsOneWidget);
      expect(store.security.activeUser, isNull);
    },
  );
}
