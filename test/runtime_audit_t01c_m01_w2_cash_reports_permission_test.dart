import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-CSH008-PERM cash history is unavailable without cash view permission',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      const id = 'm01-w2-cash-reports-restricted';
      const grants = <AppPermission>{};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: id,
          fullName: 'M01 W2 restricted cash viewer',
          username: id,
          roleId: 'm01-w2-cash-reports-restricted-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 restricted cash viewer',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewCashBox, isFalse);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: MainShell(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: store,
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.byType(CashPage), findsNothing);
      expect(find.text('Reports'), findsNothing);
      expect(find.text('Cash history'), findsNothing);
    },
  );
}
