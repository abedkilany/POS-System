import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/supplier.dart';
import 'phase5_manufacturing_transfer_test.dart' as phase5;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('supplier on-account payment is included in the accounting sync event',
      () async {
    final store = await phase5.readyPhase5SqliteStore();
    final mutationCapture = Completer<void>();
    addTearDown(() async {
      AccountingService.setMutationListener(null);
      await phase5.shutdownPhase5SqliteStoreForTesting();
    });

    const supplierId = 'm01w3-sync-supplier';
    await store.commerce.addOrUpdateSupplier(
      Supplier(
        id: supplierId,
        name: 'M01 W3 Sync Supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    AccountingService.setMutationListener(() {
      unawaited(store.sync.recordPhase8AccountingMutationForSync().then((_) {
        if (!mutationCapture.isCompleted) mutationCapture.complete();
      }).catchError((Object error, StackTrace stack) {
        if (!mutationCapture.isCompleted) {
          mutationCapture.completeError(error, stack);
        }
      }));
    });
    final db = SqliteMigrationManager.database!;

    await store.accounting.settleAccountPayment(
      accountType: 'supplier',
      accountId: supplierId,
      accountName: 'M01 W3 Sync Supplier',
      amount: 23.40,
      paymentMethod: 'Bank transfer',
      notes: 'M01 W3 sync witness',
      date: DateTime.utc(2026, 8, 23),
    );
    await mutationCapture.future;

    final voucher = await db.customSelect(
      "SELECT id FROM payment_vouchers WHERE supplier_id = ? "
      "AND notes = 'M01 W3 sync witness' AND deleted_at = ''",
      variables: const <Variable<Object>>[Variable<String>(supplierId)],
    ).getSingle();
    final voucherId = voucher.read<String>('id');
    final events = await db.customSelect(
      "SELECT payload_json FROM sync_events "
      "WHERE entity_type = 'cash_accounting_delta' "
      "ORDER BY created_at",
    ).get();
    expect(events, isNotEmpty);

    final payloads = events
        .map((row) => jsonDecode(row.read<String>('payload_json'))
            as Map<String, dynamic>)
        .toList(growable: false);
    final collections = payloads
        .expand((payload) =>
            (payload['collections'] as Map<String, dynamic>).entries)
        .fold<Map<String, List<dynamic>>>(<String, List<dynamic>>{},
            (result, entry) {
      result.putIfAbsent(entry.key, () => <dynamic>[]).addAll(
            entry.value as List<dynamic>,
          );
      return result;
    });
    final syncedVouchers = collections['paymentVouchers'] ?? const <dynamic>[];
    final syncedJournals = collections['journalEntries'] ?? const <dynamic>[];
    expect(
      syncedVouchers.any((row) =>
          (row as Map<String, dynamic>)['id'] == voucherId &&
          row['supplier_id'] == supplierId),
      isTrue,
    );
    expect(
      syncedJournals.any((row) =>
          (row as Map<String, dynamic>)['reference_id'] == voucherId &&
          row['reference_type'] == 'payment_voucher'),
      isTrue,
    );
  });
}
