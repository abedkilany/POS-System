import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A06-W2 AUX-042 concurrent integrity checks preserve the audit chain',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);

      await AuditLogger.record(
        entityType: 'maintenance',
        entityId: 'r17-aux042-concurrent-verification',
        action: 'verify_fixture',
        summary: 'R17 concurrent verification fixture',
        userId: 'r17-audit-seed',
        userName: 'R17 audit seed',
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

      await tester.pumpWidget(
        m03App(Scaffold(body: DiagnosticsPage(store: fixture.store))),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(DiagnosticsPage)));
      final verifyButton = find.widgetWithText(
        OutlinedButton,
        tr.text('verify_audit_integrity'),
      );
      expect(verifyButton, findsOneWidget);
      await tester.ensureVisible(verifyButton);

      // Launch two real UI requests without waiting for the first async query.
      await tester.tap(verifyButton);
      await tester.tap(verifyButton);
      await tester.pumpAndSettle();

      // Also overlap the exact service operation and compare both outcomes to
      // the independently read chain snapshot.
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
