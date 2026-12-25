import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-SET-018-R-01 barcode feedback preferences survive SQLite and AppStore reopen',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const configured = BarcodeFeedbackSettings(
        soundEnabled: false,
        vibrationEnabled: true,
        volume: 0.37,
      );
      await BarcodeFeedbackService.saveSettings(configured);
      final beforeRestart = BarcodeFeedbackService.loadSettings();
      expect(beforeRestart.soundEnabled, isFalse);
      expect(beforeRestart.vibrationEnabled, isTrue);
      expect(beforeRestart.volume, 0.37);

      await support.shutdownPhase5SqliteStoreForTesting();
      final status =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(status.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      await LocalDatabaseService.initialize();
      final restarted = AppStore();
      addTearDown(() async {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      });
      await restarted.runtime.initialize(hydrateHeavyData: false);
      await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);

      final afterRestart = BarcodeFeedbackService.loadSettings();
      expect(afterRestart.soundEnabled, isFalse);
      expect(afterRestart.vibrationEnabled, isTrue);
      expect(afterRestart.volume, 0.37);
    },
  );
}
