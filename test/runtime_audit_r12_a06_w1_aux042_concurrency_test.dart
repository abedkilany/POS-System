import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R12-A06-W1 AUX-042 concurrent verification preserves audit chain rows',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);

      await AuditLogger.record(
        entityType: 'maintenance',
        entityId: 'r12-aux042-concurrent-verification',
        action: 'verify_fixture',
        summary: 'Concurrent verification fixture',
        userId: 'r12-audit-seed',
        userName: 'R12 audit seed',
        sourceModule: 'maintenance',
      );

      Future<List<Map<String, Object?>>> readChainSnapshot() async =>
          (await fixture.database.customSelect(
            'SELECT id, previous_hash, record_hash FROM audit_logs ORDER BY rowid ASC',
          ).get())
              .map((row) => Map<String, Object?>.of(row.data))
              .toList(growable: false);

      final before = await readChainSnapshot();
      expect(before, isNotEmpty);

      // AUX-042.failure_atomicity is N/A/blocked at this read-only boundary:
      // verification has no write to roll back or query failure injector.
      final results = await Future.wait(<Future<AuditIntegrityResult>>[
        AuditLogger.verifyIntegrity(),
        AuditLogger.verifyIntegrity(),
      ]);

      expect(results, hasLength(2));
      expect(results.every((result) => result.ok), isTrue);
      expect(
        results.map((result) => result.checkedRows).toSet(),
        <int>{before.length},
      );
      expect(results.every((result) => result.firstInvalidId.isEmpty), isTrue);
      expect(await readChainSnapshot(), before);
    },
  );
}
