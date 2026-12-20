import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/dashboard/dashboard_snapshot_service.dart';
import 'package:ventio/features/reports/reports_snapshot_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';

class _ReadGate extends QueryInterceptor {
  _ReadGate(this.marker);

  final String marker;
  final result = Completer<List<Map<String, Object?>>>();
  final release = Completer<void>();
  bool armed = false;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    if (!armed || !statement.contains(marker)) {
      return executor.runSelect(statement, args);
    }
    armed = false;
    final rows = await executor.runSelect(statement, args);
    // SQLite has finished reading. Pause only publication of these rows so
    // the test can write and expose a newer revision without a database lock.
    result.complete(rows);
    await release.future;
    return rows;
  }
}

final _reference = DateTime(2026, 7, 14, 12);

Future<({VentioDriftDatabase db, AppStore store})> _fixture(
  _ReadGate gate,
  String storeId,
) async {
  final db = VentioDriftDatabase(NativeDatabase.memory().interceptWith(gate));
  await db.initializeFoundation();
  await LocalDatabaseService.useSqliteDatabaseForTesting(db);
  addTearDown(LocalDatabaseService.resetForTesting);

  final store = AppStore();
  addTearDown(store.dispose);
  final identity = AppIdentity.defaults(
    deviceId: 'audit-snapshot-device',
    platform: AppPlatformType.windows,
  ).copyWith(storeId: storeId, branchId: 'BR-AUDSNAPSHOT');
  await store.runtime.updateIdentityDuringSetup(identity);
  expect(store.runtime.identity.storeId, storeId);
  await _insertInvoice(db, store, id: 'snapshot-first-invoice', amount: 10);
  return (db: db, store: store);
}

Future<void> _insertInvoice(
  VentioDriftDatabase db,
  AppStore store, {
  required String id,
  required double amount,
}) async {
  // Typed document setup isolates cache publication from sale posting. Rebuild
  // daily metrics explicitly so their independent invalidation cannot cause
  // a false positive in the in-flight revision test.
  final sale = Sale(
    id: id,
    invoiceNo: 'INV-$id',
    customerName: 'Audit snapshot customer',
    date: _reference,
    status: 'Credit',
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    discount: 0,
    transactionAmount: amount,
    baseAmount: amount,
    storeId: store.runtime.identity.storeId,
    branchId: store.runtime.identity.branchId,
    items: [
      SaleItem(
        productId: 'audit-snapshot-product',
        productName: 'Snapshot item',
        quantity: 1,
        unitPrice: amount,
        unitCost: 4,
      ),
    ],
  );
  await BusinessSqliteStore.upsertEntityPayload(
    db,
    BusinessSqliteStore.salesKey,
    sale.toJson(),
  );
  await BusinessSqliteStore.refreshDailyMetrics(db);
  await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.salesKey);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an older in-flight report cannot be published under a newer revision',
      () async {
    final gate = _ReadGate('AS monthPurchases');
    final fixture = await _fixture(gate, 'ST-AUDREPORT');
    const reports = ReportsSnapshotService();
    final oldRevision = fixture.store.runtime.reportsRevision;
    gate.armed = true;
    final pending = reports.summaryFor(fixture.store, now: _reference);
    try {
      final rows = await gate.result.future.timeout(const Duration(seconds: 10));
      expect(rows.single['todaySales'], 10);
      await _insertInvoice(
        fixture.db,
        fixture.store,
        id: 'snapshot-second-invoice',
        amount: 30,
      );
      expect(fixture.store.runtime.reportsRevision, isNot(oldRevision));
    } finally {
      gate.release.complete();
    }
    await pending;
    final cached = reports.peekSummary(fixture.store, now: _reference);
    final fresh = await reports.summaryFor(fixture.store, now: _reference);
    expect(
      {
        'no stale result labelled current': cached == null ||
            (cached['todaySales'] == 40 && cached['monthSales'] == 40),
        'current sales': (fresh['todaySales'], fresh['monthSales']),
      },
      {
        'no stale result labelled current': true,
        'current sales': (40.0, 40.0),
      },
    );
  });

  test('an older in-flight dashboard cannot poison the persisted revision cache',
      () async {
    final gate = _ReadGate('AS invoiceCount');
    final fixture = await _fixture(gate, 'ST-AUDDASHBOARD');
    const dashboard = DashboardSnapshotService();
    final storeId = fixture.store.runtime.identity.storeId;
    final oldRevision = fixture.store.runtime.dashboardRevision;
    gate.armed = true;
    final pending = dashboard.buildState(fixture.store, now: _reference);
    try {
      final rows = await gate.result.future.timeout(const Duration(seconds: 10));
      expect(rows.single['sales'], 10);
      await _insertInvoice(
        fixture.db,
        fixture.store,
        id: 'snapshot-second-invoice',
        amount: 30,
      );
      expect(fixture.store.runtime.dashboardRevision, isNot(oldRevision));
    } finally {
      gate.release.complete();
    }
    await pending;
    final currentRevision = fixture.store.runtime.dashboardRevision;
    final cached = await dashboard.loadCachedSummary(storeId: storeId);
    final row = await fixture.db.customSelect(
      "SELECT value FROM settings WHERE key = 'dashboard_snapshot_summary_v2'",
    ).getSingleOrNull();
    final persisted = row == null
        ? null
        : jsonDecode(row.read<String>('value')) as Map<String, dynamic>;
    await dashboard.buildState(fixture.store, now: _reference);
    final fresh = await dashboard.loadCachedSummary(storeId: storeId);
    expect(
      {
        'no stale result labelled current': cached == null ||
            cached.dashboardRevision != currentRevision ||
            (cached.summary['todaySalesTotal'] == 40 &&
                cached.summary['todayInvoiceCount'] == 2),
        'no stale result persisted as current':
            persisted?['dashboardRevision'] != currentRevision ||
                ((persisted?['summary'] as Map?)?['todaySalesTotal'] == 40),
        'current revision': fresh?.dashboardRevision,
        'current summary': (
          fresh?.summary['todaySalesTotal'],
          fresh?.summary['todayInvoiceCount'],
        ),
      },
      {
        'no stale result labelled current': true,
        'no stale result persisted as current': true,
        'current revision': currentRevision,
        'current summary': (40.0, 2),
      },
    );
  });
}
