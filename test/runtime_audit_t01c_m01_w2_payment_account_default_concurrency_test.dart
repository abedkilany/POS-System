import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-ACC010-CONC concurrent default payment accounts leave one default and both records',
    () async {
      await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      Future<void> create(String name) => AccountingService.createPaymentAccount(
            name: name,
            type: 'wallet',
            accountId: 'acc_cash',
            isDefault: true,
            storeId: 'm01-w2-acc010-store',
            branchId: 'main',
          );

      await Future.wait<void>(<Future<void>>[
        create('M01 W2 concurrent wallet A'),
        create('M01 W2 concurrent wallet B'),
      ]);

      final callers = await database.customSelect(
        "SELECT id, name, type, is_default, is_active, account_id "
        "FROM payment_accounts WHERE name IN (?, ?) AND deleted_at = '' "
        'ORDER BY name',
        variables: const <Variable<Object>>[
          Variable<String>('M01 W2 concurrent wallet A'),
          Variable<String>('M01 W2 concurrent wallet B'),
        ],
      ).get();
      expect(callers, hasLength(2));
      expect(
        callers.map((row) => row.read<String>('name')),
        orderedEquals(<String>[
          'M01 W2 concurrent wallet A',
          'M01 W2 concurrent wallet B',
        ]),
      );
      expect(callers.every((row) => row.read<int>('is_active') == 1), isTrue);
      expect(
        callers.every((row) => row.read<String>('account_id') == 'acc_cash'),
        isTrue,
      );

      final defaults = await database.customSelect(
        "SELECT id, name FROM payment_accounts "
        "WHERE type = 'wallet' AND is_default = 1 AND is_active = 1 "
        "AND deleted_at = ''",
      ).get();
      expect(defaults, hasLength(1));
      expect(
        <String>{
          'M01 W2 concurrent wallet A',
          'M01 W2 concurrent wallet B',
        }.contains(defaults.single.read<String>('name')),
        isTrue,
      );
      expect(
        callers.where((row) => row.read<int>('is_default') == 1),
        hasLength(1),
      );
    },
  );
}
