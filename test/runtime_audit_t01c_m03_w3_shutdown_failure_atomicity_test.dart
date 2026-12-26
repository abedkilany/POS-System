import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('M03 busy shutdown checkpoint closes cleanly and preserves committed row',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('m03-shutdown-busy-');
    final file = File('${directory.path}/store.sqlite');
    final database = VentioDriftDatabase(NativeDatabase(file));
    final reader = VentioDriftDatabase(NativeDatabase(file));
    final releaseReader = Completer<void>();
    Future<void>? heldRead;
    addTearDown(() async {
      if (!releaseReader.isCompleted) releaseReader.complete();
      await heldRead;
      if (identical(SqliteMigrationManager.database, database)) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
      }
      await reader.close();
      await directory.delete(recursive: true);
    });

    await database.initializeFoundation();
    await database.customStatement(
      'CREATE TABLE m03_shutdown_atomicity '
      '(id INTEGER PRIMARY KEY, value TEXT NOT NULL)',
    );
    await database.customStatement(
      'INSERT INTO m03_shutdown_atomicity (id, value) VALUES (1, ?)',
      variables: const <Variable<Object>>[
        Variable<String>('committed-before-busy-checkpoint'),
      ],
    );
    await reader.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);

    final readerHasSnapshot = Completer<void>();
    heldRead = reader.transaction(() async {
      final row = await reader.customSelect(
        'SELECT value FROM m03_shutdown_atomicity WHERE id = 1',
      ).getSingle();
      expect(row.read<String>('value'), 'committed-before-busy-checkpoint');
      readerHasSnapshot.complete();
      await releaseReader.future;
    });
    await readerHasSnapshot.future;

    await SqliteMigrationManager.shutdown(maxAttempts: 1);

    expect(SqliteMigrationManager.database, isNull);
    expect(SqliteMigrationManager.isInitialized, isFalse);
    expect(SqliteMigrationManager.lastError, isA<StateError>());

    releaseReader.complete();
    await heldRead;
    final reopened = VentioDriftDatabase(NativeDatabase(file));
    try {
      await reopened.initializeFoundation();
      final row = await reopened.customSelect(
        'SELECT value FROM m03_shutdown_atomicity WHERE id = 1',
      ).getSingle();
      expect(row.read<String>('value'), 'committed-before-busy-checkpoint');
    } finally {
      await reopened.close();
    }
  });
}
