import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'existing-store Direct recovery denies a backup manager without sync-manage permission',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          hostDeviceId: 'm03-w1-existing-host',
        ),
      );
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w1-recovery-backup-only',
          fullName: 'M03 recovery backup-only',
          username: 'm03-recovery-backup-only',
          passwordHash: '',
          roleId: 'm03-w1-recovery-backup-only',
        ),
        currentRole: 'm03-w1-recovery-backup-only',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.backupManage,
        },
        rememberLogin: false,
      );
      final identityBefore = fixture.store.runtime.identity.toJson();
      final directBefore = VpsControlPlaneSettings.load().toJson();
      m03UseWideView(tester);

      await tester.pumpWidget(m03App(Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                SettingsBackupActions.recoverExistingStore(context, fixture.store),
            child: const Text('Run existing-store recovery action'),
          ),
        ),
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.text('Run existing-store recovery action')),
      );
      await tester.tap(find.text('Run existing-store recovery action'));
      await tester.pumpAndSettle();

      expect(find.text(tr.text('permission_sync_manage_required')), findsOneWidget);
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(VpsControlPlaneSettings.load().toJson(), directBefore);
    },
  );
}
