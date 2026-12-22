import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('database key deletion is repeat-safe and can be restored after reopen',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_key_delete_');
    final file = File('${directory.path}/isolated.sqlite');
    const key = 'w18_delete_restore_fixture';
    const value = '{"keep":"this exact raw value"}';

    await LocalDatabaseService.resetForTesting();
    try {
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      await LocalDatabaseService.setString(key, value);
      expect(await LocalDatabaseService.getString(key), value);

      await LocalDatabaseService.deleteString(key);
      expect(LocalDatabaseService.getString(key), isNull);
      var count = await db.customSelect(
        'SELECT COUNT(*) AS count FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(count.data['count'], 0);

      await LocalDatabaseService.deleteString(key);
      count = await db.customSelect(
        'SELECT COUNT(*) AS count FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(count.data['count'], 0);

      await LocalDatabaseService.resetForTesting();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      expect(LocalDatabaseService.getString(key), isNull);
      count = await db.customSelect(
        'SELECT COUNT(*) AS count FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(count.data['count'], 0);

      await LocalDatabaseService.setString(key, value);
      expect(await LocalDatabaseService.getString(key), value);
      final restored = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(restored.data['value'], value);
      final integrity = await db.customSelect('PRAGMA integrity_check').getSingle();
      expect(integrity.data.values.single, 'ok');
    } finally {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
