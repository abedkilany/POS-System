import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('SYS-038 overlapping raw-key writes leave one complete JSON value',
      () async {
    final fixture = await M03Fixture.open();
    const key = 'm03_w2_raw_concurrent_value_v1';
    const first = '{"writer":"first","sequence":1}';
    const second = '{"writer":"second","sequence":2}';

    await Future.wait<void>(<Future<void>>[
      LocalDatabaseService.setString(key, first),
      LocalDatabaseService.setString(key, second),
    ]);

    final stored = await fixture.database.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString(key),
      ],
    ).getSingle();
    final value = jsonDecode(stored.read<String>('value')) as Map<String, dynamic>;
    expect(
      value,
      anyOf(
        <String, Object>{'writer': 'first', 'sequence': 1},
        <String, Object>{'writer': 'second', 'sequence': 2},
      ),
    );
  });
}
