import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/manufacturing_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _manufacturingHarness(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: ManufacturingPage(store: store),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  testWidgets(
    'AUD-T01C-M02-W1-MFG-011 print action is unavailable without manufacturing access',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-bom-print-denied',
          fullName: 'Restricted manufacturing user',
          username: 'm02-w1-bom-print-denied',
          passwordHash: '',
          roleId: 'm02-w1-bom-print-denied',
        ),
        currentRole: 'm02-w1-bom-print-denied',
        permissions: const <String>{AppPermission.inventoryView},
        rememberLogin: false,
      );

      await tester.pumpWidget(_manufacturingHarness(store));
      await tester.pumpAndSettle();

      final tr = AppLocalizations.of(
        tester.element(find.byType(ManufacturingPage)),
      );
      expect(find.text(tr.text('no_access_manufacturing_tools')), findsOneWidget);
      expect(find.byIcon(Icons.print_outlined), findsNothing);
      expect(store.inventory.billsOfMaterials, isEmpty);
    },
  );
}
