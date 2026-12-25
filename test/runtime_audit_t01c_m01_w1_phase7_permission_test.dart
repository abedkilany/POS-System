import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm01-w1-maintenance-reader',
        fullName: 'M01 W1 maintenance reader',
        username: 'm01-w1-maintenance-reader',
        passwordHash: '',
        roleId: 'm01-w1-maintenance-reader-role',
        extraPermissions: <String>{AppPermission.maintenanceView},
      ),
      currentRole: 'M01 W1 maintenance reader',
      permissions: const <String>{AppPermission.maintenanceView},
      rememberLogin: false,
    );
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUX-018 migration action is disabled without maintenance manage permission',
    (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: MaintenancePage(store: store),
      ));
      await tester.pump();

      expect(store.security.hasPermission(AppPermission.maintenanceView), isTrue);
      expect(store.security.canManageMaintenance, isFalse);
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('CashPhase7MigrationButton')),
      );
      expect(button.onPressed, isNull);
    },
  );
}
