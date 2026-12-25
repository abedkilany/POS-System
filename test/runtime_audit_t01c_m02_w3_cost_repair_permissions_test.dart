import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _maintenanceApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: MaintenancePage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W3-AUX-015-P-01 maintenance viewer cannot start product cost repair',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w3-cost-repair-permission-product',
        code: 'M02-W3-COST-REPAIR',
        stock: 4,
      ));
      expect(store.catalog.stockTrackedProducts, hasLength(1));
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w3-maintenance-viewer',
          fullName: 'M02 W3 Maintenance Viewer',
          username: 'm02-w3-maintenance-viewer',
          passwordHash: '',
          roleId: 'm02-w3-maintenance-viewer',
        ),
        currentRole: 'M02 W3 Maintenance Viewer',
        permissions: <String>{AppPermission.maintenanceView},
        rememberLogin: false,
      );

      await tester.pumpWidget(_maintenanceApp(store));
      await tester.pumpAndSettle();

      final tr = AppLocalizations.of(
        tester.element(find.byType(MaintenancePage)),
      );
      final repairButton = find.widgetWithText(
        FilledButton,
        tr.text('repair_product_costs'),
      );
      expect(repairButton, findsOneWidget);
      expect(store.security.canManageMaintenance, isFalse);
      expect(tester.widget<FilledButton>(repairButton).onPressed, isNull);
    },
  );
}
