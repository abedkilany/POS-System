import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(() async {
    AccountingService.setMutationListener(null);
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  test(
    'AUD-T01C-M01-W2-ACC005-SYNC account role mutation serializes both mapping rows into accounting sync payload',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      await store.sync.recordPhase8AccountingMutationForSync();
      final priorIds = store.sync.changes.map((change) => change.id).toSet();
      final account = await AccountingService.createAccount(
        code: 'M01-W2-ACC005-SYNC',
        name: 'M01 W2 account role sync target',
        type: 'revenue',
        normalBalance: 'credit',
      );

      var syncCapture = Future<void>.value();
      AccountingService.setMutationListener(() {
        store.notifyListeners();
        syncCapture = store.sync.recordPhase8AccountingMutationForSync();
      });
      await AccountingService.updateAccountRole(
        roleKey: 'sales_revenue',
        accountId: account.id,
      );
      await syncCapture;

      final database = SqliteMigrationManager.database!;
      final serializedState = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'sync_changes_v1'",
      ).getSingle();
      final changes = (jsonDecode(serializedState.read<String>('value')) as List)
          .cast<Map<String, dynamic>>();
      final matchingEvents = changes.where((change) {
        if (priorIds.contains(change['id'])) return false;
        if (change['entityType'] != 'cash_accounting_delta') return false;
        final payload = change['payload'];
        if (payload is! Map) return false;
        final collections = payload['collections'];
        return collections is Map && collections['accountingSettings'] is List;
      }).toList(growable: false);
      expect(matchingEvents, hasLength(1));

      final payload = Map<String, dynamic>.from(
        matchingEvents.single['payload'] as Map,
      );
      final collections = Map<String, dynamic>.from(
        payload['collections'] as Map,
      );
      final serializedSettings = (collections['accountingSettings'] as List)
          .cast<Map<String, dynamic>>();
      final roleRows = serializedSettings.where((row) =>
          <String>{
            'role_sales_revenue_account_id',
            'default_sales_account_id',
          }.contains(row['key']));
      expect(roleRows, hasLength(2));
      expect(
        roleRows
            .map((row) => '${row['key']}=${row['account_id']}')
            .toSet(),
        <String>{
          'role_sales_revenue_account_id=${account.id}',
          'default_sales_account_id=${account.id}',
        },
      );

      final durableRoleRows = await database.customSelect(
        "SELECT key, account_id FROM accounting_settings "
        "WHERE key IN ('role_sales_revenue_account_id', 'default_sales_account_id') "
        'ORDER BY key',
      ).get();
      expect(durableRoleRows, hasLength(2));
      expect(
        durableRoleRows
            .every((row) => row.read<String>('account_id') == account.id),
        isTrue,
      );
    },
  );
}
