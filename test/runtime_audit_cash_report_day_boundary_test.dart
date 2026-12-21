import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  test(
    'reports cash totals for the local calendar day from UTC ledger instants',
    () async {
      final db = VentioDriftDatabase(NativeDatabase.memory());
      await db.initializeFoundation();
      addTearDown(db.close);

      final reference = DateTime(2026, 6, 30, 12);
      final localStart = DateTime(
        reference.year,
        reference.month,
        reference.day,
      );
      final localEnd = DateTime(
        reference.year,
        reference.month,
        reference.day + 1,
      );
      final entries = <(String, DateTime, String, double)>[
        (
          'before-day',
          localStart.subtract(const Duration(milliseconds: 1)),
          'in',
          11,
        ),
        ('at-start', localStart, 'in', 10),
        (
          'inside-day',
          localStart.add(const Duration(hours: 12)),
          'out',
          7,
        ),
        (
          'before-end',
          localEnd.subtract(const Duration(milliseconds: 1)),
          'in',
          5,
        ),
        ('at-end', localEnd, 'out', 13),
      ];

      for (final (id, localTime, direction, amount) in entries) {
        final utcTime = localTime.toUtc().toIso8601String();
        await db.customInsert(
          '''
          INSERT INTO cash_ledger_transactions
            (id, type, direction, amount, cash_location_id, payment_method,
             occurred_at, created_at, updated_at)
          VALUES (?, 'audit_boundary', ?, ?, 'cl_main_drawer', 'Cash', ?, ?, ?)
          ''',
          variables: <Variable<Object>>[
            Variable<String>(id),
            Variable<String>(direction),
            Variable<double>(amount),
            Variable<String>(utcTime),
            Variable<String>(utcTime),
            Variable<String>(utcTime),
          ],
        );
      }

      final report = await BusinessSqliteStore.buildReportsSummary(
        db,
        reference: reference,
      );

      expect(report['todayCashIn'], 15);
      expect(report['todayCashOut'], 7);
      expect((report['todayCashInByMethod'] as Map<String, double>)['Cash'], 15);
      expect((report['todayCashOutByMethod'] as Map<String, double>)['Cash'], 7);
    },
  );
}
