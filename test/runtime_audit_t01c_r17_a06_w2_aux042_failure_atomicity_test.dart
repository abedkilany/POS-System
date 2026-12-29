import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A06-W2 AUX-042 audit query failure leaves the durable chain unchanged',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp('r17-a06-aux042-');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final file = File('${directory.path}/audit.sqlite');
      var fixture = await tester.runAsync(() => M03Fixture.open(file: file));
      expect(fixture, isNotNull);
      var activeFixture = fixture!;

      await AuditLogger.record(
        entityType: 'maintenance',
        entityId: 'r17-aux042-query-failure',
        action: 'query_failure_fixture',
        summary: 'R17 audit query failure fixture',
        userId: 'r17-audit-seed',
        userName: 'R17 audit seed',
        sourceModule: 'maintenance',
      );

      Future<List<Map<String, Object?>>> readChainSnapshot() async =>
          (await activeFixture.database.customSelect(
            '''
              SELECT id, entity_id, action, summary, previous_hash, record_hash
              FROM audit_logs ORDER BY rowid ASC
            ''',
          ).get())
              .map((row) => Map<String, Object?>.of(row.data))
              .toList(growable: false);

      final before = await readChainSnapshot();
      expect(before, isNotEmpty);

      // Hide the table only for the duration of the read. The verifier's
      // SELECT then fails before it can inspect or change any audit row.
      await activeFixture.database
          .customStatement('ALTER TABLE audit_logs RENAME TO r17_audit_logs_hidden');
      try {
        await expectLater(
          AuditLogger.verifyIntegrity(),
          throwsA(anything),
        );
      } finally {
        await activeFixture.database.customStatement(
          'ALTER TABLE r17_audit_logs_hidden RENAME TO audit_logs',
        );
      }

      expect(await readChainSnapshot(), before);
      await activeFixture.close();
      fixture = await tester.runAsync(() => M03Fixture.open(file: file));
      expect(fixture, isNotNull);
      activeFixture = fixture!;
      expect(await readChainSnapshot(), before);
      final recoveredResult = await AuditLogger.verifyIntegrity();
      expect(recoveredResult.ok, isTrue);
      expect(recoveredResult.checkedRows, before.length);
      expect(await readChainSnapshot(), before);
      await activeFixture.close();
    },
  );
}
