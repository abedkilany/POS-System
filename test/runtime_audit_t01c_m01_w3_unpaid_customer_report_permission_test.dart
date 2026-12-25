import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/customers/customers_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'unpaid customer report action follows ledger permission',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const authorizedGrants = <String>{
        AppPermission.customersView,
        AppPermission.customersLedgerView,
      };
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w3-unpaid-report-reader',
          fullName: 'M01 W3 unpaid report reader',
          username: 'm01-w3-unpaid-report-reader',
          roleId: 'm01-w3-unpaid-report-reader-role',
          passwordHash: '',
          extraPermissions: authorizedGrants,
        ),
        currentRole: 'M01 W3 unpaid report reader',
        permissions: authorizedGrants,
        rememberLogin: false,
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: CustomersPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(CustomersPage)));
      final authorizedAction = find.widgetWithText(
        FilledButton,
        tr.text('print_unpaid_customer_accounts'),
      );
      expect(authorizedAction, findsOneWidget);
      expect(
        tester.widget<FilledButton>(authorizedAction).onPressed,
        isNotNull,
      );

      const deniedGrants = <String>{AppPermission.customersView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w3-unpaid-report-viewer',
          fullName: 'M01 W3 customer viewer',
          username: 'm01-w3-unpaid-report-viewer',
          roleId: 'm01-w3-unpaid-report-viewer-role',
          passwordHash: '',
          extraPermissions: deniedGrants,
        ),
        currentRole: 'M01 W3 customer viewer',
        permissions: deniedGrants,
        rememberLogin: false,
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.widgetWithText(FilledButton, tr.text('print_unpaid_customer_accounts')),
        findsNothing,
      );
    },
  );
}
