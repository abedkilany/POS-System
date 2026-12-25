import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/purchases/purchase_workstation_page.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'purchase draft line entry is disabled for view-only actor',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const grants = <String>{AppPermission.purchasesView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w3-purchase-viewer',
          fullName: 'M01 W3 purchase viewer',
          username: 'm01-w3-purchase-viewer',
          roleId: 'm01-w3-purchase-viewer-role',
          passwordHash: '',
          extraPermissions: grants,
        ),
        currentRole: 'M01 W3 purchase viewer',
        permissions: grants,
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
        home: PurchasesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      expect(store.security.canViewPurchases, isTrue);
      expect(store.security.canManagePurchases, isFalse);
      expect(find.text(tr.text('purchases')), findsOneWidget);
      final newPurchase = find.widgetWithText(
        FilledButton,
        tr.text('new_purchase'),
      );
      expect(newPurchase, findsOneWidget);
      expect(tester.widget<FilledButton>(newPurchase).onPressed, isNull);
      expect(find.byType(AlertDialog), findsNothing);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: PurchaseWorkstationPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('no_access_purchase_records')), findsOneWidget);
      expect(find.text('W02 fixture product'), findsNothing);
    },
  );
}
