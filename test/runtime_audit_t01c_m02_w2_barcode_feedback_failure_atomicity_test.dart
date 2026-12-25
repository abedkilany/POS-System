import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-SET-018-FA-01 second feedback setting write failure preserves a split',
    () async {
      await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      await BarcodeFeedbackService.saveSettings(
        const BarcodeFeedbackSettings(
          soundEnabled: true,
          vibrationEnabled: true,
          volume: 0.85,
        ),
      );
      await database.customStatement('''
        CREATE TRIGGER w2_reject_barcode_feedback_vibration
        BEFORE INSERT ON settings
        WHEN NEW.key = 'barcode_feedback_vibration_enabled_v1'
        BEGIN
          SELECT RAISE(ABORT, 'injected barcode feedback vibration failure');
        END
      ''');

      try {
        await expectLater(
          BarcodeFeedbackService.saveSettings(
            const BarcodeFeedbackSettings(
              soundEnabled: false,
              vibrationEnabled: false,
              volume: 0.37,
            ),
          ),
          throwsA(anything),
        );

        final settings = BarcodeFeedbackService.loadSettings();
        expect(settings.soundEnabled, isFalse);
        expect(settings.vibrationEnabled, isTrue);
        expect(settings.volume, 0.85);
        final durableRows = await database.customSelect(
          "SELECT key, value FROM settings WHERE key IN (?, ?, ?) ORDER BY key",
          variables: <Variable<Object>>[
            Variable<String>('barcode_feedback_sound_enabled_v1'),
            Variable<String>('barcode_feedback_vibration_enabled_v1'),
            Variable<String>('barcode_feedback_volume_v1'),
          ],
        ).get();
        final values = <String, String>{
          for (final row in durableRows)
            row.read<String>('key'): row.read<String>('value'),
        };
        expect(values['barcode_feedback_sound_enabled_v1'], 'false');
        expect(values['barcode_feedback_vibration_enabled_v1'], 'true');
        expect(values['barcode_feedback_volume_v1'], '0.85');
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_barcode_feedback_vibration',
        );
      }
    },
  );
}
