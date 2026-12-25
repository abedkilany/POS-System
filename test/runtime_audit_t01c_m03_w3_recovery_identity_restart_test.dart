import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 recovery identity export uses the persisted identity after database reopen',
    (tester) async {
      m03UseWideView(tester);
      final root = Directory.systemTemp.createTempSync('m03-identity-restart-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile =
          File('${root.path}${Platform.pathSeparator}store.sqlite');
      final original = await M03Fixture.open(file: databaseFile);
      const recoveryKey = 'RK-M03-IDENTITY-RESTART';
      await original.store.runtime.updateIdentityDuringSetup(
        original.store.runtime.identity.copyWith(recoveryKey: recoveryKey),
      );

      await original.store.runtime.prepareForShutdown();
      await LocalDatabaseService.resetForTesting();
      final reopened = await M03Fixture.open(file: databaseFile);
      expect(reopened.store.runtime.identity.storeId, 'ST-M03AUDIT');
      expect(reopened.store.runtime.identity.branchId, 'BR-M03AUDIT');
      expect(reopened.store.runtime.identity.recoveryKey, recoveryKey);

      final outputDirectory =
          Directory('${root.path}${Platform.pathSeparator}exports')
            ..createSync(recursive: true);
      final output = File(
        '${outputDirectory.path}${Platform.pathSeparator}identity.json',
      );
      final picker = M03SavePicker(output.path);
      m03UsePicker(picker);
      await tester.pumpWidget(m03App(Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                SettingsBackupActions.downloadRecoveryFile(context, reopened.store),
            child: const Text('Open recovery identity export'),
          ),
        ),
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(
        find.text('Open recovery identity export'),
      ));
      await tester.tap(find.text('Open recovery identity export'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      final contents = await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(
          FilledButton,
          tr.text('download_recovery_file'),
        ));
        return m03ReadWrittenJson(output);
      }) as Map<String, dynamic>;
      await tester.pumpAndSettle();

      expect(picker.requests, hasLength(1));
      expect(contents['format'], 'ventio_store_recovery_file');
      expect(contents['storeId'], 'ST-M03AUDIT');
      expect(contents['branchId'], 'BR-M03AUDIT');
      final consumed = reopened.store.recovery
          .parseRecoveryFileJson(output.readAsStringSync());
      expect(consumed['recoveryKey'], recoveryKey);
    },
  );
}
