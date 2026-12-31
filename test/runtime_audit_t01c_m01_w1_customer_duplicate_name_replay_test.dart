import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';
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
    'CUS-001.retry_idempotency duplicate-name replay is rejected without customer or log writes',
    () async {
      const firstId = 'M01-W1-CUS001-FIRST';
      const replayId = 'M01-W1-CUS001-REPLAY';
      const customerName = 'M01 W1 CUS001 Unique Customer';
      final database = SqliteMigrationManager.database!;

      Future<Map<String, Object?>> persistedState() async {
        final customers = await database.customSelect(
          '''
          SELECT id, name, phone, address, deleted_at
          FROM customers
          WHERE lower(trim(name)) = lower(?) AND deleted_at = ''
          ORDER BY id
          ''',
          variables: const <Variable<Object>>[
            Variable<String>(customerName),
          ],
        ).get();
        final events = await database.customSelect(
          '''
          SELECT entity_id, operation, payload_json
          FROM sync_events
          WHERE entity_type = 'customer' AND entity_id IN (?, ?)
          ORDER BY entity_id, operation
          ''',
          variables: const <Variable<Object>>[
            Variable<String>(firstId),
            Variable<String>(replayId),
          ],
        ).get();
        final pending = await database.customSelect(
          '''
          SELECT entity_id, operation, payload_json
          FROM pending_sync_changes
          WHERE entity_type = 'customer' AND entity_id IN (?, ?)
          ORDER BY entity_id, operation
          ''',
          variables: const <Variable<Object>>[
            Variable<String>(firstId),
            Variable<String>(replayId),
          ],
        ).get();
        final customerAudits = await database.customSelect(
          '''
          SELECT entity_id, action, summary
          FROM audit_logs WHERE entity_type = 'customer' AND entity_id IN (?, ?)
          ORDER BY entity_id, action
          ''',
          variables: const <Variable<Object>>[
            Variable<String>(firstId),
            Variable<String>(replayId),
          ],
        ).get();
        final createLogs = await database.customSelect(
          '''
          SELECT action, details
          FROM app_logs
          WHERE area = 'customers' AND action = 'create_customer'
            AND (details LIKE ? OR details LIKE ?)
          ORDER BY details
          ''',
          variables: const <Variable<Object>>[
            Variable<String>('%customerId=$firstId%'),
            Variable<String>('%customerId=$replayId%'),
          ],
        ).get();
        return <String, Object?>{
          'customers': customers.map((row) => row.data).toList(growable: false),
          'events': events.map((row) => row.data).toList(growable: false),
          'pending': pending.map((row) => row.data).toList(growable: false),
          'audits': customerAudits.map((row) => row.data).toList(growable: false),
          'logs': createLogs.map((row) => row.data).toList(growable: false),
        };
      }

      await store.commerce.addOrUpdateCustomer(
        Customer(
          id: firstId,
          name: customerName,
          phone: '555-cus001-first',
          address: 'M01 W1 CUS001 address',
        ),
      );
      await AppLogger.counts();
      final beforeReplay = await persistedState();
      expect(beforeReplay['customers'], hasLength(1));
      expect(beforeReplay['events'], hasLength(1));
      expect(beforeReplay['pending'], hasLength(1));
      expect(beforeReplay['logs'], hasLength(1));

      await expectLater(
        store.commerce.addOrUpdateCustomer(
          Customer(
            id: replayId,
            name: '  $customerName  ',
            phone: '555-cus001-first',
            address: 'M01 W1 CUS001 address',
          ),
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message.toString(),
            'duplicate-name rejection',
            contains('Customer name already exists'),
          ),
        ),
      );
      await AppLogger.counts();

      expect(await persistedState(), beforeReplay);
      expect(
        store.commerce.customers.where(
          (customer) => customer.name == customerName,
        ).map((customer) => customer.id),
        <String>[firstId],
      );
    },
  );
}
