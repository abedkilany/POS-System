import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<int> _checkpointAuditCount(M03Fixture fixture) async {
  final row = await fixture.database.customSelect(
    "SELECT COUNT(*) AS count FROM audit_logs WHERE action = 'recovery_checkpoint_created'",
  ).getSingle();
  return row.read<int>('count');
}

Future<void> _assertCheckpointDenied(
  WidgetTester tester, {
  required M03Fixture fixture,
  required Set<String> permissions,
  required bool maintenanceGranted,
  required bool exportGranted,
  required String actorId,
}) async {
  await fixture.store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: 'M03 restricted checkpoint actor',
      username: actorId,
      passwordHash: '',
      roleId: actorId,
    ),
    currentRole: actorId,
    permissions: permissions,
    rememberLogin: false,
  );

  expect(
    fixture.store.security.hasPermission(AppPermission.maintenanceManage),
    maintenanceGranted,
  );
  expect(
    fixture.store.security.hasPermission(AppPermission.backupExport),
    exportGranted,
  );
  final beforeCheckpoint =
      LocalDatabaseService.getString('phase10_last_recovery_checkpoint_v1');
  final beforeBackupSuccess = LocalAutoBackupService.lastSuccessAt();
  final beforeAuditCount = await _checkpointAuditCount(fixture);

  m03UseWideView(tester);
  await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
  await tester.pumpAndSettle();
  final tr = AppLocalizations.of(
    tester.element(find.byType(MaintenancePage)),
  );
  final createCheckpoint = find.widgetWithText(
    FilledButton,
    tr.text('create_recovery_checkpoint'),
  );

  expect(createCheckpoint, findsOneWidget);
  expect(tester.widget<FilledButton>(createCheckpoint).onPressed, isNull);
  await tester.tap(createCheckpoint);
  await tester.pumpAndSettle();

  // Also exercise the service boundary directly: either missing grant must be
  // rejected before artifact, metadata, or audit effects can occur.
  await expectLater(
    DisasterRecoveryService(fixture.store).createVerifiedCheckpoint(),
    throwsA(isA<StateError>()),
  );

  expect(
    LocalDatabaseService.getString('phase10_last_recovery_checkpoint_v1'),
    beforeCheckpoint,
  );
  expect(LocalAutoBackupService.lastSuccessAt(), beforeBackupSuccess);
  expect(await _checkpointAuditCount(fixture), beforeAuditCount);
}

void main() {
  testWidgets(
    'M03 checkpoint creation denies an actor without backup export grant',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await _assertCheckpointDenied(
        tester,
        fixture: fixture,
        permissions: const <String>{AppPermission.maintenanceManage},
        maintenanceGranted: true,
        exportGranted: false,
        actorId: 'm03-maintenance-only',
      );
    },
  );

  testWidgets(
    'M03 checkpoint creation denies an actor without maintenance grant',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await _assertCheckpointDenied(
        tester,
        fixture: fixture,
        permissions: const <String>{AppPermission.backupExport},
        maintenanceGranted: false,
        exportGranted: true,
        actorId: 'm03-export-only',
      );
    },
  );
}
