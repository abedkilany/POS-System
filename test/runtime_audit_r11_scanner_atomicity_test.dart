import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  setUp(() async { await support.readyPhase5SqliteStore(); });
  tearDown(support.shutdownPhase5SqliteStoreForTesting);
  test('scanner feedback settings roll back together on a failed write',
      () async {
    final db = SqliteMigrationManager.database!;
    const soundKey = 'barcode_feedback_sound_enabled_v1';
    const vibrationKey = 'barcode_feedback_vibration_enabled_v1';
    const volumeKey = 'barcode_feedback_volume_v1';
    const trigger = 'audit_fail_barcode_feedback_volume';

    const before = BarcodeFeedbackSettings(
      soundEnabled: true,
      vibrationEnabled: true,
      volume: 0.85,
    );
    await BarcodeFeedbackService.saveSettings(before);

    Future<Map<String, String>> readSettings(String table) async {
      final rows = await db.customSelect(
        'SELECT key, value FROM $table WHERE key IN (?, ?, ?)',
        variables: <Variable<Object>>[
          const Variable<String>(soundKey),
          const Variable<String>(vibrationKey),
          const Variable<String>(volumeKey),
        ],
      ).get();
      return <String, String>{
        for (final row in rows)
          row.data['key'] as String: row.data['value'] as String,
      };
    }

    const preimage = <String, String>{
      soundKey: 'true', vibrationKey: 'true', volumeKey: '0.85',
    };
    expect(await readSettings('settings'), preimage);
    expect(await readSettings('local_key_values'), preimage);
    await db.customStatement('''
      CREATE TRIGGER $trigger BEFORE INSERT ON settings
      WHEN NEW.key = '$volumeKey'
      BEGIN SELECT RAISE(ABORT, 'injected barcode feedback write failure'); END;
    ''');

    try {
      await expectLater(
        BarcodeFeedbackService.saveSettings(const BarcodeFeedbackSettings(
          soundEnabled: false,
          vibrationEnabled: false,
          volume: 0.2,
        )),
        throwsA(anything),
      );
    } finally {
      await db.customStatement('DROP TRIGGER IF EXISTS $trigger');
    }
    expect(await readSettings('settings'), preimage);
    expect(await readSettings('local_key_values'), preimage);
    expect(BarcodeFeedbackService.loadSettings().soundEnabled, isTrue);
    expect(BarcodeFeedbackService.loadSettings().vibrationEnabled, isTrue);
    expect(BarcodeFeedbackService.loadSettings().volume, 0.85);
    await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
    expect(BarcodeFeedbackService.loadSettings().soundEnabled, isTrue);
    expect(BarcodeFeedbackService.loadSettings().vibrationEnabled, isTrue);
    expect(BarcodeFeedbackService.loadSettings().volume, 0.85);

    await BarcodeFeedbackService.saveSettings(const BarcodeFeedbackSettings(
      soundEnabled: false, vibrationEnabled: false, volume: 0.2,
    ));
    const postimage = <String, String>{
      soundKey: 'false', vibrationKey: 'false', volumeKey: '0.20',
    };
    expect(await readSettings('settings'), postimage);
    expect(await readSettings('local_key_values'), postimage);
    expect(BarcodeFeedbackService.loadSettings().soundEnabled, isFalse);
    expect(BarcodeFeedbackService.loadSettings().vibrationEnabled, isFalse);
    expect(BarcodeFeedbackService.loadSettings().volume, 0.2);
  });

}
