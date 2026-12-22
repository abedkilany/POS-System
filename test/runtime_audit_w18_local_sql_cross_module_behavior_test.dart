import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/database_sql_editor_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('application scalar writes are visible through SQL after reopen',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_cross_module_');
    final file = File('${directory.path}/isolated.sqlite');
    const key = 'w18_cross_module_fixture';
    const expected = 'persisted-via-local-database-service';
    await LocalDatabaseService.resetForTesting();
    try {
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      await LocalDatabaseService.setString(key, expected);

      final sqlView = await DatabaseSqlEditorService.runScript(
        "SELECT key, value FROM settings WHERE key = '$key'",
        allowWrites: false,
      );
      expect(sqlView.single.rows, <Map<String, Object?>>[
        <String, Object?>{'key': key, 'value': expected},
      ]);

      await LocalDatabaseService.resetForTesting();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      expect(await LocalDatabaseService.getString(key), expected);

      final reopenedSqlView = await DatabaseSqlEditorService.runScript(
        "SELECT value FROM settings WHERE key = '$key'",
        allowWrites: false,
      );
      expect(reopenedSqlView.single.rows, <Map<String, Object?>>[
        <String, Object?>{'value': expected},
      ]);
    } finally {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
