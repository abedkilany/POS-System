import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUX-029 sync delta carries the exact accounting account payload',
    () async {
      await store.sync.ensureLoaded();
      final account = await AccountingService.createAccount(
        code: 'M01-W1-AUX029-PAYLOAD',
        name: 'M01 W1 delta payload account',
        type: 'expense',
        normalBalance: 'debit',
      );
      await LocalDatabaseService.setString(
        'phase8_accounting_sync_cursor_v1',
        DateTime.utc(2000).toIso8601String(),
      );
      final before = store.sync.changes
          .where((change) => change.entityType == 'cash_accounting_delta')
          .length;

      await store.sync.recordPhase8AccountingMutationForSync();

      final deltas = store.sync.changes
          .where((change) => change.entityType == 'cash_accounting_delta')
          .toList(growable: false);
      expect(deltas, hasLength(before + 1));
      final collections = deltas.last.payload['collections'] as Map;
      final accounts = collections['accountingAccounts'] as List<dynamic>;
      final matching = accounts.whereType<Map>().where(
            (row) => row['id'] == account.id,
          );
      expect(matching, hasLength(1));
      expect(matching.single['code'], 'M01-W1-AUX029-PAYLOAD');
      expect(matching.single['name'], 'M01 W1 delta payload account');
      expect(matching.single['type'], 'expense');
      expect(matching.single['normalBalance'], 'debit');
    },
  );
}
