import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/settings/users_permissions_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: child,
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'role manager can access role controls without user controls (R34)',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(
        const UserRole(
          id: 'audit-r34-role-manager',
          name: 'Role manager',
          permissions: <String>{AppPermission.rolesManage},
        ),
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateUser(
        const AppUser(
          id: 'audit-r34-employee',
          fullName: 'Role Manager Employee',
          username: 'audit_r34_employee',
          passwordHash: '',
          roleId: 'audit-r34-role-manager',
        ),
        password: 'AuditR34Pass123',
      );
      expect(
        await store.security.login('audit_r34_employee', 'AuditR34Pass123'),
        isTrue,
      );

      await tester.pumpWidget(_wrap(UsersPermissionsPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(UsersPermissionsPage)),
      );

      expect(find.text(tr.text('roles')), findsOneWidget);
      final addRole = find.widgetWithText(FilledButton, tr.text('add_role'));
      expect(addRole, findsOneWidget);
      expect(tester.widget<FilledButton>(addRole).onPressed, isNotNull);
      expect(find.text(tr.text('users')), findsOneWidget);
      expect(find.text(tr.text('add_user')), findsNothing);
      expect(
        find.text('You can view roles, but user management is not available.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
