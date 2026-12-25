import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapMaintenancePage(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: MaintenancePage(store: store),
    );

Future<void> _setMaintenanceActor(
  AppStore store, {
  required bool canManage,
}) async {
  final grants = <String>{AppPermission.maintenanceView};
  if (canManage) grants.add(AppPermission.maintenanceManage);
  final actorId = canManage ? 'm01-w1-maintenance-manager' : 'm01-w1-maintenance-viewer';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-maintenance-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: 'M01 W1 maintenance test actor',
    permissions: grants,
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'Cash Phase 7 migration button is gated by maintenance permission',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await _setMaintenanceActor(store, canManage: false);
      await tester.pumpWidget(_wrapMaintenancePage(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final migrationButton =
          find.byKey(const ValueKey('CashPhase7MigrationButton'));
      expect(migrationButton, findsOneWidget);
      expect(tester.widget<FilledButton>(migrationButton).onPressed, isNull);
      await tester.ensureVisible(migrationButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(migrationButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(AlertDialog), findsNothing);

      await _setMaintenanceActor(store, canManage: true);
      await tester.pumpWidget(_wrapMaintenancePage(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.widget<FilledButton>(migrationButton).onPressed, isNotNull);
      expect(find.byType(AlertDialog), findsNothing);
    },
  );
}
