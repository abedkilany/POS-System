import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02 costing method transition is independently visible in SQLite', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.inventory.setInventoryCostingMethod(
      InventoryCostingMethod.fifo,
      reason: 'M02-W2 storage witness',
    );
    expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.fifo);

    final rows = await SqliteMigrationManager.database!.customSelect(
      '''SELECT id, method, reason, effective_to
         FROM costing_method_history
         WHERE method = ? AND reason = ?''',
      variables: const [
        Variable<String>('fifo'),
        Variable<String>('M02-W2 storage witness'),
      ],
    ).get();
    expect(rows, hasLength(1));
    expect(rows.single.read<String>('id'), isNotEmpty);
    expect(rows.single.read<String>('method'), 'fifo');
    expect(rows.single.read<String>('reason'), 'M02-W2 storage witness');
    expect(rows.single.read<String>('effective_to'), '');

    final snapshotChunks =
        await store.sync.exportSnapshotChunks(kind: 'full_store');
    final snapshot = store.sync.snapshotPayloadFromChunks(snapshotChunks);
    final history = (snapshot['costingMethodHistory'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final serializedTransition = history.singleWhere(
      (row) => row['id'] == rows.single.read<String>('id'),
    );
    expect(serializedTransition['id'], rows.single.read<String>('id'));
    expect(serializedTransition['method'], 'fifo');
    expect(serializedTransition['reason'], 'M02-W2 storage witness');
    expect(serializedTransition['effectiveTo'], isNull);
  });
}
