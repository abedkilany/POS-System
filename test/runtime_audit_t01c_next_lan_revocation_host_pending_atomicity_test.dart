import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-NEXT-A04-SYS-044-HOST-01 pending revocation keys roll back together',
    () async {
      final fixture = await M03Fixture.open(role: DeviceRole.host);
      addTearDown(fixture.close);
      const keys = <String>[
        'sync_monitoring_wipe_pending_devices_v1',
        'sync_monitoring_suspended_devices_v1',
        'sync_monitoring_wipe_pending_device_tokens_v1',
        'sync_monitoring_wipe_pending_command_ids_v1',
      ];
      final before = <String, String?>{
        for (final key in keys) key: LocalDatabaseService.getString(key),
      };
      await fixture.database.customStatement('''
        CREATE TRIGGER r18_sys044_abort_wipe_command
        BEFORE INSERT ON settings
        WHEN NEW.key = 'sync_monitoring_wipe_pending_command_ids_v1'
        BEGIN SELECT RAISE(ABORT, 'R18 SYS-044 Host command persistence fault'); END
      ''');
      try {
        await expectLater(
          SyncDeviceAccessStore.markWipePending(
            'r18-sys044-host-client',
            deviceToken: 'r18-sys044-host-token',
            commandId: 'r18-sys044-host-command',
          ),
          throwsA(isA<Object>()),
        );
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER IF EXISTS r18_sys044_abort_wipe_command',
        );
      }

      for (final key in keys) {
        expect(LocalDatabaseService.getString(key), before[key], reason: key);
        final durable = await fixture.database.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: <Variable<Object>>[Variable<String>(key)],
        ).getSingleOrNull();
        expect(durable?.read<String>('value'), before[key], reason: key);
      }
      expect(
        SyncDeviceAccessStore.isWipePending('r18-sys044-host-client'),
        isFalse,
      );
      expect(
        SyncDeviceAccessStore.wipePendingCommandIds()
            .containsKey('r18-sys044-host-client'),
        isFalse,
      );
    },
  );
}
