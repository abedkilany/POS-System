import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('busy shutdown checkpoint closes safely and preserves committed WAL data',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_busy_close_');
    final file = File('${directory.path}/isolated.sqlite');
    VentioDriftDatabase? managed;
    VentioDriftDatabase? reader;
    try {
      managed = VentioDriftDatabase(NativeDatabase(file));
      await managed.initializeFoundation();
      await managed.customStatement(
        'CREATE TABLE shutdown_fixture (id INTEGER PRIMARY KEY, value TEXT NOT NULL)',
      );
      await managed.customStatement(
        "INSERT INTO shutdown_fixture (id, value) VALUES (1, 'committed-before-lock')",
      );
      SqliteMigrationManager.useDatabaseForTesting(managed);

      reader = VentioDriftDatabase(NativeDatabase(file));
      await reader.initializeFoundation();
      await reader.customStatement('BEGIN DEFERRED TRANSACTION');
      final snapshot = await reader.customSelect(
        'SELECT value FROM shutdown_fixture WHERE id = 1',
      ).getSingle();
      expect(snapshot.data['value'], 'committed-before-lock');

      await managed.customStatement(
        "UPDATE shutdown_fixture SET value = 'committed-in-wal' WHERE id = 1",
      );
      await SqliteMigrationManager.shutdown(maxAttempts: 1);
      managed = null;

      expect(SqliteMigrationManager.database, isNull);
      expect(SqliteMigrationManager.isInitialized, isFalse);
      expect(SqliteMigrationManager.lastError, isA<StateError>());

      await reader.customStatement('ROLLBACK');
      await reader.close();
      reader = null;

      final reopened = VentioDriftDatabase(NativeDatabase(file));
      try {
        await reopened.initializeFoundation();
        final durable = await reopened.customSelect(
          'SELECT value FROM shutdown_fixture WHERE id = 1',
        ).getSingle();
        expect(durable.data['value'], 'committed-in-wal');
        final integrity = await reopened.customSelect(
          'PRAGMA integrity_check',
        ).getSingle();
        expect(integrity.data.values.single, 'ok');
      } finally {
        await reopened.close();
      }
    } finally {
      if (reader != null) {
        try {
          await reader.customStatement('ROLLBACK');
        } catch (_) {
          // The reader may already have been closed after the checkpoint path.
        }
        await reader.close();
      }
      if (managed != null && identical(SqliteMigrationManager.database, managed)) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
      } else if (managed != null) {
        await managed.close();
      }
      await directory.delete(recursive: true);
    }
  });
}
