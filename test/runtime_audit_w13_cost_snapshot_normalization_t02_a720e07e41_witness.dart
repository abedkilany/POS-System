import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _countCosts(String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM product_costs WHERE $where',
    variables: vars,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<void> _insertCost({
  required String id,
  required String productId,
  required String updatedAt,
  required double averageCost,
  String deletedAt = '',
}) async {
  await SqliteMigrationManager.database!.customStatement(
    '''
    INSERT INTO product_costs
      (id, entity_type, created_at, updated_at, deleted_at, product_id,
       average_cost, last_cost, currency_code, store_id, branch_id)
    VALUES (?, 'productCost', ?, ?, ?, ?, ?, ?, 'USD', 'W13-STORE', 'W13-BRANCH')
    ''',
    <Object?>[
      id,
      '2025-01-01T00:00:00.000Z',
      updatedAt,
      deletedAt,
      productId,
      averageCost,
      averageCost,
    ],
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // These cases normalize real SQLite rows, including blank IDs and retained
  // historical tombstones; no source text or mock persistence is involved.
  // AUD-T01C-W13-AUX-073-NORMAL
  // AUD-T01C-W13-AUX-073-INVALID_BOUNDARY
  // AUD-T01C-W13-AUX-073-PHYSICAL_READS_WRITES
  // AUD-T01C-W13-AUX-073-CROSS_MODULE
  // AUD-T01C-W13-AUX-073-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-AUX-073-REVERSAL
  // AUD-T01C-W13-AUX-073-RESTART
  // AUD-T01C-M02-W2-AUX-073-RESTART-01
  test('foundation initialization retains the active cost across a database reopen',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    await db.customStatement(
      'DROP INDEX IF EXISTS idx_product_costs_product_active',
    );
    const sameTime = '2026-01-01T00:00:00.000Z';
    await _insertCost(
      id: 'w13-cost-a',
      productId: 'w13-cost-product',
      updatedAt: sameTime,
      averageCost: 2,
    );
    await _insertCost(
      id: 'w13-cost-z',
      productId: 'w13-cost-product',
      updatedAt: sameTime,
      averageCost: 5,
    );
    await _insertCost(
      id: 'w13-cost-deleted',
      productId: 'w13-cost-product',
      updatedAt: '2026-02-01T00:00:00.000Z',
      averageCost: 9,
      deletedAt: '2026-02-02T00:00:00.000Z',
    );
    await _insertCost(
      id: 'w13-empty-a',
      productId: '',
      updatedAt: sameTime,
      averageCost: 1,
    );
    await _insertCost(
      id: 'w13-empty-b',
      productId: '   ',
      updatedAt: sameTime,
      averageCost: 3,
    );

    await db.initializeFoundation();

    expect(
      await _countCosts(
        "product_id = 'w13-cost-product' AND deleted_at = ''",
        const <Variable<Object>>[],
      ),
      1,
    );
    final current = await db.customSelect(
      "SELECT id, average_cost FROM product_costs "
      "WHERE product_id = 'w13-cost-product' AND deleted_at = ''",
    ).getSingle();
    // When timestamps tie, lexicographically greater ID is the deterministic
    // retained snapshot, independent of production cleanup implementation.
    expect(current.data['id'], 'w13-cost-z');
    expect(current.data['average_cost'], 5);
    expect(
      await _countCosts(
        "product_id = 'w13-cost-product' AND deleted_at <> ''",
        const <Variable<Object>>[],
      ),
      1,
    );
    expect(
      await _countCosts("trim(product_id) = ''", const <Variable<Object>>[]),
      2,
    );
    final index = await db.customSelect(
      "SELECT COUNT(*) AS n FROM sqlite_master "
      "WHERE type = 'index' AND name = 'idx_product_costs_product_active'",
    ).getSingle();
    expect((index.data['n'] as num).toInt(), 1);

    final repositoryCosts = await LocalDatabaseService.getProductCostsFromSqlite();
    expect(repositoryCosts, isNotNull);
    final visible = repositoryCosts!.singleWhere(
      (cost) => cost.productId == 'w13-cost-product',
    );
    expect(visible.averageCost, 5);
    await db.initializeFoundation();
    expect(
      await _countCosts(
        "product_id = 'w13-cost-product' AND deleted_at = ''",
        const <Variable<Object>>[],
      ),
      1,
    );

    // Close the actual SQLite connection, then reopen the validated file and
    // construct a fresh application store. Reading through the reopened
    // connection distinguishes durable recovery from the still-live instance.
    await store.runtime.prepareForShutdown();
    store.dispose();
    await SqliteMigrationManager.shutdown();
    final reopenStatus =
        await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    expect(reopenStatus.sqliteFoundationReady, isTrue);
    await LocalDatabaseService.useSqliteDatabaseForTesting(
      SqliteMigrationManager.database!,
    );
    await LocalDatabaseService.initialize();
    final restarted = AppStore();
    await restarted.runtime.initialize(hydrateHeavyData: false);
    final reopenedActiveRows = await SqliteMigrationManager.database!
        .customSelect(
      "SELECT id, average_cost FROM product_costs "
      "WHERE product_id = 'w13-cost-product' AND deleted_at = ''",
    ).get();
    expect(reopenedActiveRows, hasLength(1));
    expect(reopenedActiveRows.single.read<String>('id'), 'w13-cost-z');
    expect(reopenedActiveRows.single.read<double>('average_cost'), 5);
    final reloadedCosts = await LocalDatabaseService.getProductCostsFromSqlite();
    expect(reloadedCosts, isNotNull);
    expect(reloadedCosts!.singleWhere((cost) => cost.productId == 'w13-cost-product').averageCost, 5);
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

  // AUD-T01C-W13-AUX-073-FAILURE_ATOMICITY
  // AUD-T01C-W13-AUX-073-CONCURRENCY check the migration's
  // rollback and overlapping startup-recovery behavior.
  test('normalization failure rolls back and overlapping foundation retries converge',
      () async {
    await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    await db.customStatement(
      'DROP INDEX IF EXISTS idx_product_costs_product_active',
    );
    await _insertCost(
      id: 'w13-cost-fail-a',
      productId: 'w13-cost-failure',
      updatedAt: '2026-03-01T00:00:00.000Z',
      averageCost: 2,
    );
    await _insertCost(
      id: 'w13-cost-fail-b',
      productId: 'w13-cost-failure',
      updatedAt: '2026-04-01T00:00:00.000Z',
      averageCost: 6,
    );
    await db.customStatement('''
      CREATE TEMP TRIGGER w13_reject_cost_dedupe
      BEFORE DELETE ON product_costs
      WHEN OLD.product_id = 'w13-cost-failure'
      BEGIN SELECT RAISE(ABORT, 'W13 injected cost normalization failure'); END
      ''');
    try {
      await expectLater(
        db.initializeFoundation(),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W13 injected cost normalization failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w13_reject_cost_dedupe');
    }
    expect(
      await _countCosts(
        "product_id = 'w13-cost-failure' AND deleted_at = ''",
        const <Variable<Object>>[],
      ),
      2,
    );
    final indexAfterFailure = await db.customSelect(
      "SELECT COUNT(*) AS n FROM sqlite_master "
      "WHERE type = 'index' AND name = 'idx_product_costs_product_active'",
    ).getSingle();
    expect((indexAfterFailure.data['n'] as num).toInt(), 0);

    await Future.wait(<Future<void>>[
      db.initializeFoundation(),
      db.initializeFoundation(),
    ]);
    expect(
      await _countCosts(
        "product_id = 'w13-cost-failure' AND deleted_at = ''",
        const <Variable<Object>>[],
      ),
      1,
    );
  });
}
