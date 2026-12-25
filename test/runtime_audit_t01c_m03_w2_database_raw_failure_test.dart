import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('SYS-038 mirror failure exposes the raw-key write split', () async {
    final fixture = await M03Fixture.open();
    const key = 'm03_w2_raw_failure_v1';
    const before = '{"phase":"before"}';
    const changed = '{"phase":"changed"}';
    await LocalDatabaseService.setString(key, before);
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_abort_raw_key_mirror
      BEFORE INSERT ON local_key_values
      WHEN NEW.key = 'm03_w2_raw_failure_v1'
      BEGIN
        SELECT RAISE(ABORT, 'injected raw key mirror failure');
      END;
    ''');

    await expectLater(
      LocalDatabaseService.setString(key, changed),
      throwsA(anything),
    );
    final settingsValue = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString(key),
      ],
    ).getSingle();
    final mirrorValue = await fixture.database.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString(key),
      ],
    ).getSingle();
    expect(settingsValue.read<String>('value'), changed);
    expect(mirrorValue.read<String>('value'), before);
  });
}
