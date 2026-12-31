import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/customer.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'new customer identity and contact fields survive SQLite reopen',
    () async {
      const customerId = 'm01-w1-customer-restart';
      await store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'W1 Restart Customer',
          phone: '555-4100',
          address: '41 W1 Restart Road',
        ),
      );

      await support.shutdownPhase5SqliteStoreForTesting();
      final foundation =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(foundation.sqliteFoundationReady, isTrue);
      final reopenedDatabase = SqliteMigrationManager.database!;
      await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
      await LocalDatabaseService.initialize();
      final reopened = AppStore();
      addTearDown(() async {
        await reopened.runtime.prepareForShutdown();
        reopened.dispose();
      });
      await reopened.runtime.initialize();
      expect(await reopened.security.login('owner', 'OwnerPass123'), isTrue);
      await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);

      final matches = reopened.commerce.customers
          .where((customer) => customer.id == customerId)
          .toList();
      expect(matches, hasLength(1));
      expect(matches.single.name, 'W1 Restart Customer');
      expect(matches.single.phone, '555-4100');
      expect(matches.single.address, '41 W1 Restart Road');
    },
  );
}
