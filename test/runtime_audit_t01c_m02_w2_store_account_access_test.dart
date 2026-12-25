import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/account/store_account_dashboard_page.dart';
import 'package:ventio/features/security/login_gate_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(() async {
    await AccountAuthCache.clear();
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  testWidgets(
    'AUD-T01C-M02-W2-AUX-008 account dashboard requires persisted owner account session',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await AccountAuthCache.clear();

      Widget loginGate(String key) => MaterialApp(
            key: ValueKey<String>(key),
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
              child: const Scaffold(body: Text('Local workspace')),
              onLocaleChanged: (_) {},
            ),
          );

      await tester.pumpWidget(loginGate('without-account-session'));
      await tester.pumpAndSettle();
      expect(find.byType(StoreAccountDashboardPage), findsNothing);

      await AccountAuthService.cacheOnlineResult(
        const AccountAuthResult(
          ok: true,
          accountId: 'm02-w2-account',
          storeId: 'M02-W2-STORE',
          branchId: 'M02-W2-BRANCH',
          subscriptionStatus: 'active',
          username: 'm02_owner',
          storeSlug: 'm02-w2-store',
          storeName: 'M02 W2 Account Store',
          loginName: 'm02_owner@example.test',
          accountType: 'store_owner',
          accountToken: 'm02-w2-account-token',
        ),
        mode: 'login',
      );
      final rawCache = LocalDatabaseService.getString(AccountAuthCache.key);
      expect(rawCache, isNotNull);
      final durableAccount = jsonDecode(rawCache!) as Map<String, dynamic>;
      expect(durableAccount['accountId'], 'm02-w2-account');
      expect(durableAccount['storeId'], 'M02-W2-STORE');
      expect(
        LocalDatabaseService.getSecureString('account_auth_account_token_v1'),
        'm02-w2-account-token',
      );
      final persisted = AccountAuthCache.load();
      expect(persisted, isNotNull);
      expect(persisted!.accountId, 'm02-w2-account');
      expect(persisted.storeId, 'M02-W2-STORE');
      expect(persisted.storeName, 'M02 W2 Account Store');
      expect(persisted.accountToken, 'm02-w2-account-token');

      await tester.pumpWidget(loginGate('with-account-session'));
      await tester.pumpAndSettle();
      expect(find.byType(StoreAccountDashboardPage), findsOneWidget);
      expect(find.text('M02 W2 Account Store'), findsOneWidget);
      expect(find.text('m02_owner@example.test'), findsOneWidget);
      // AUD-T01C-M02-W2-AUX-008-NORMAL: the owning LoginGate exposes the cached
      // active account and matching store identity in its dashboard overview.
      expect(find.text('ACTIVE'), findsOneWidget);
      expect(find.text('M02-W2-STORE'), findsOneWidget);
    },
  );
}
