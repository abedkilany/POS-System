import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/security/login_gate_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'M02-W1 support password reset rejects a local-only login name',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.recoverOnlineStoreOwnerIdentity(
        storeId: 'ST-M02W1RESET',
        branchId: 'BR-M02W1RESET',
        storeName: 'M02 W1 reset store',
        username: 'owner',
        password: 'OwnerPass123',
        activateUser: false,
      );
      final originalOwnerHash = store.security.storeOwnerUser!.passwordHash;
      await tester.pumpWidget(
        MaterialApp(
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
        ),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(LoginGatePage)));
      await tester.tap(find.text(tr.text('forgot_password')));
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      final loginField = find.descendant(
        of: dialog,
        matching: find.byType(TextField),
      ).first;
      await tester.enterText(loginField, 'owner');
      await tester.tap(find.widgetWithText(
        FilledButton,
        tr.text('password_reset_submit'),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text(tr.text('password_reset_login_required')), findsOneWidget);
      expect(store.security.storeOwnerUser!.passwordHash, originalOwnerHash);
      expect(store.security.activeUser, isNull);
    },
  );
}
