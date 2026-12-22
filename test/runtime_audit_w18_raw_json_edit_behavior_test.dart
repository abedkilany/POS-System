import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/database_sql_editor_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('raw JSON value edit is shared, retry-safe and durable', () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_raw_json_');
    final file = File('${directory.path}/isolated.sqlite');
    const key = 'w18_raw_json_setting';
    const before = '{"label":"before","count":1}';
    const edited = '{"label":"edited","count":2,"enabled":true}';

    await LocalDatabaseService.resetForTesting();
    try {
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      await LocalDatabaseService.setString(key, before);

      await LocalDatabaseService.setString(key, edited);
      await LocalDatabaseService.setString(key, edited);
      final editedView = await DatabaseSqlEditorService.runScript(
        "SELECT value FROM settings WHERE key = '$key'",
        allowWrites: false,
      );
      expect(editedView.single.rows, <Map<String, Object?>>[
        <String, Object?>{'value': edited},
      ]);

      await LocalDatabaseService.resetForTesting();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      expect(await LocalDatabaseService.getString(key), edited);

      final reopenedSql = await DatabaseSqlEditorService.runScript(
        "SELECT value FROM settings WHERE key = '$key'",
        allowWrites: false,
      );
      expect(reopenedSql.single.rows, <Map<String, Object?>>[
        <String, Object?>{'value': edited},
      ]);
      final integrity = await db.customSelect('PRAGMA integrity_check').getSingle();
      expect(integrity.data.values.single, 'ok');
    } finally {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
