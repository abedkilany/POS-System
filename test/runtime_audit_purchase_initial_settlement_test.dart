import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _seedPurchaseProduct(AppStore store) async {
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: 'audit-initial-payment-product',
      code: 'AUD-INITIAL-PAYMENT',
      stock: 0,
      price: 10,
      cost: 4,
    ),
  );
}

Future<Purchase> _createPurchaseWithFailedInitialPayment(AppStore store) async {
  final db = SqliteMigrationManager.database!;
  await db.customStatement('''
    CREATE TEMP TRIGGER audit_fail_initial_purchase_payment
    BEFORE INSERT ON payment_vouchers
    BEGIN
      SELECT RAISE(ABORT, 'audit injected initial payment failure');
    END
  ''');
  try {
    await expectLater(
      store.commerce.createPurchase(
        supplierId: 'audit-initial-payment-supplier',
        supplierName: 'Audit supplier',
        receiveNow: true,
        paymentStatus: 'partial',
        paymentMethod: 'Bank transfer',
        paidAmount: 12,
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'audit-initial-payment-product',
            productName: 'Coffee',
            quantity: 10,
            unitCost: 4,
          ),
        ],
      ),
      throwsA(predicate<Object>(
        (error) => error.toString().contains('audit injected initial payment failure'),
      )),
    );
  } finally {
    await db.customStatement(
      'DROP TRIGGER IF EXISTS audit_fail_initial_purchase_payment',
    );
  }

  final purchases = await BusinessSqliteStore.readPurchases(db);
  expect(purchases, hasLength(1));
  return purchases.single;
}

Future<int> _countRows(
  String table, {
  String where = '1 = 1',
  List<Variable<Object>> variables = const <Variable<Object>>[],
}) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: variables,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('purchase settlement rejects invalid amounts and nonpayable documents',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedPurchaseProduct(store);
    final db = SqliteMigrationManager.database!;
    Future<Purchase> createInvoice({required bool received}) =>
        store.commerce.createPurchase(
          supplierId: 'audit-initial-payment-supplier',
          supplierName: 'Audit supplier',
          receiveNow: received,
          paymentStatus: 'credit',
          paymentMethod: 'Credit',
          items: const [
            PurchaseItem(
              productId: 'audit-initial-payment-product',
              productName: 'Coffee',
              quantity: 5,
              unitCost: 4,
            ),
          ],
        );
    Future<void> authorizeReversal() async {
      expect(await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ), isTrue);
    }

    final received = await createInvoice(received: true);
    final draft = await createInvoice(received: false);
    final cancelled = await createInvoice(received: true);
    await authorizeReversal();
    await store.commerce.cancelPurchase(cancelled.id, reason: 'Audit fixture');
    await authorizeReversal();
    final returned = await store.commerce.createPurchaseReturn(
      sourcePurchaseId: received.id,
      items: [
        PurchaseItem(
          sourceLineId: received.items.single.lineId,
          productId: 'audit-initial-payment-product',
          productName: 'Coffee',
          quantity: 1,
          unitCost: 4,
        ),
      ],
      reason: 'Audit fixture',
    );
    expect(returned.isPurchaseReturn, isTrue);
    const rejectedKey = 't01c-rejected-purchase-settlement';
    Future<Purchase> attempt(String id, double amount, {double discount = 0}) =>
        store.commerce.settlePurchasePayment(
          purchaseId: id,
          amount: amount,
          discount: discount,
          paymentMethod: 'Bank transfer',
          idempotencyKey: rejectedKey,
        );

    Future<List<Map<String, Object?>>> purchaseCaches() async {
      final rows = await db.customSelect(
        'SELECT id, status, paid_amount, payment_status FROM purchases ORDER BY id',
      ).get();
      return rows.map((row) => row.data).toList();
    }

    final before = await purchaseCaches();
    final beforeVouchers = await _countRows('payment_vouchers');
    final beforeAllocations = await _countRows('payment_allocations');
    for (final (amount, discount) in [
      (0.0, 0.0),
      (-1.0, 2.0),
      (double.nan, 0.0),
      (1.0, -0.01),
      (1.0, double.infinity),
    ]) {
      await expectLater(
        attempt(received.id, amount, discount: discount),
        throwsArgumentError,
      );
    }
    for (final id in ['t01c-purchase-not-found', draft.id, cancelled.id]) {
      await expectLater(
        attempt(id, 1),
        throwsA(isA<StateError>().having(
          (error) => error.message, 'message',
          'Purchase is not available for payment.',
        )),
      );
    }
    await expectLater(
      attempt(returned.id, 1),
      throwsA(isA<StateError>().having(
        (error) => error.message, 'message',
        'Purchase returns are settled through the purchase return refund action.',
      )),
    );
    await expectLater(
      attempt(received.id, 99),
      throwsA(isA<StateError>().having(
        (error) => error.message, 'message',
        'Payment exceeds the remaining purchase balance.',
      )),
    );
    expect(await purchaseCaches(), before);
    expect(await _countRows('payment_vouchers'), beforeVouchers);
    expect(await _countRows('payment_allocations'), beforeAllocations);
  });

  test(
    'failed initial payment leaves the posted purchase snapshot unpaid',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _seedPurchaseProduct(store);
      final pending = await _createPurchaseWithFailedInitialPayment(store);

      expect(pending.isReceived, isTrue);
      expect(pending.paymentStatus, 'credit');
      expect(pending.paidAmount, 0);
      expect(pending.balanceDue, 40);
      expect(pending.postedSnapshot, isNotNull);
      expect(pending.postedSnapshot!.paymentStatus, 'credit');
      expect(pending.postedSnapshot!.totals.paid, 0);
      expect(
        pending.postedSnapshot!.totals.remaining,
        40,
      );

      expect(
        await store.inventory.totalStockFromSqlite(
          'audit-initial-payment-product',
        ),
        10,
      );
      expect(
        await _countRows(
          'journal_entries',
          where: "reference_type = 'purchase' AND reference_id = ? "
              "AND status = 'posted' AND deleted_at = ''",
          variables: <Variable<Object>>[
            Variable<String>(pending.id),
          ],
        ),
        1,
      );
      expect(
        await _countRows(
          'payment_vouchers',
          where: 'idempotency_key = ?',
          variables: <Variable<Object>>[
            Variable<String>('${pending.id}:initial-payment:v1'),
          ],
        ),
        0,
      );
      expect(
        await _countRows(
          'payment_allocations',
          where: "reference_type = 'purchase' AND reference_id = ? "
              "AND deleted_at = '' AND status = 'active'",
          variables: <Variable<Object>>[
            Variable<String>(pending.id),
          ],
        ),
        0,
      );
    },
  );

  test(
    'failed initial settlement can be retried once with the same identity',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _seedPurchaseProduct(store);
      final db = SqliteMigrationManager.database!;
      final pending = await _createPurchaseWithFailedInitialPayment(store);
      final idempotencyKey = '${pending.id}:initial-payment:v1';

      await store.commerce.settlePurchasePayment(
        purchaseId: pending.id,
        amount: 12,
        paymentMethod: 'Bank transfer',
        notes: 'Retry initial payment after injected failure',
        idempotencyKey: idempotencyKey,
        date: DateTime.utc(2026, 12, 20),
      );

      var persisted = await BusinessSqliteStore.readPurchases(db);
      expect(persisted, hasLength(1));
      expect(persisted.single.paymentStatus, 'partial');
      expect(persisted.single.paidAmount, 12);
      expect(persisted.single.balanceDue, 28);
      expect(persisted.single.postedSnapshot!.totals.paid, 12);
      expect(persisted.single.postedSnapshot!.paymentStatus, 'partial');

      final voucherRows = await db.customSelect(
        'SELECT id FROM payment_vouchers WHERE idempotency_key = ?',
        variables: <Variable<Object>>[
          Variable<String>(idempotencyKey),
        ],
      ).get();
      expect(voucherRows, hasLength(1));
      final voucherId = voucherRows.single.read<String>('id');

      await store.commerce.settlePurchasePayment(
        purchaseId: pending.id,
        amount: 12,
        paymentMethod: 'Bank transfer',
        notes: 'Retry initial payment after injected failure',
        idempotencyKey: idempotencyKey,
        date: DateTime.utc(2026, 12, 20),
      );

      persisted = await BusinessSqliteStore.readPurchases(db);
      expect(persisted, hasLength(1));
      expect(persisted.single.paymentStatus, 'partial');
      expect(persisted.single.paidAmount, 12);
      expect(await store.inventory.totalStockFromSqlite(
        'audit-initial-payment-product',
      ), 10);
      expect(
        await _countRows(
          'payment_vouchers',
          where: 'idempotency_key = ?',
          variables: <Variable<Object>>[
            Variable<String>(idempotencyKey),
          ],
        ),
        1,
      );
      expect(
        await _countRows(
          'payment_allocations',
          where: "voucher_type = 'payment' AND voucher_id = ? "
              "AND reference_type = 'purchase' AND reference_id = ? "
              "AND allocation_kind = 'allocation' AND status = 'active' "
              "AND deleted_at = ''",
          variables: <Variable<Object>>[
            Variable<String>(voucherId),
            Variable<String>(pending.id),
          ],
        ),
        1,
      );
      expect(
        await _countRows(
          'journal_entries',
          where: "reference_type = 'payment_voucher' AND reference_id = ? "
              "AND status = 'posted' AND deleted_at = ''",
          variables: <Variable<Object>>[
            Variable<String>(voucherId),
          ],
        ),
        1,
      );
      expect(
        await _countRows(
          'journal_entries',
          where: "reference_type = 'purchase' AND reference_id = ? "
              "AND status = 'posted' AND deleted_at = ''",
          variables: <Variable<Object>>[
            Variable<String>(pending.id),
          ],
        ),
        1,
      );
    },
  );

  test('purchase settlement applies the discount to debt without overstating cash',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedPurchaseProduct(store);
    final purchase = await _createPurchaseWithFailedInitialPayment(store);
    final db = SqliteMigrationManager.database!;
    const acceptedKey = 'audit-settlement-cash-plus-discount';
    const excessKey = 'audit-settlement-cash-plus-excess-discount';

    await expectLater(
      store.commerce.settlePurchasePayment(
        purchaseId: purchase.id,
        amount: 39,
        discount: 2,
        paymentMethod: 'Bank transfer',
        idempotencyKey: excessKey,
      ),
      throwsA(isA<StateError>().having(
        (error) => error.message, 'message',
        'Payment exceeds the remaining purchase balance.',
      )),
    );
    expect(
      await _countRows('payment_vouchers', where: 'idempotency_key = ?',
          variables: const <Variable<Object>>[Variable<String>(excessKey)]),
      0,
    );
    expect(
      (await BusinessSqliteStore.readPurchases(db)).single.balanceDue,
      40,
    );

    final updated = await store.commerce.settlePurchasePayment(
      purchaseId: purchase.id,
      amount: 12,
      discount: 3,
      paymentMethod: 'Bank transfer',
      idempotencyKey: acceptedKey,
    );
    expect(updated.id, purchase.id);
    expect(updated.paymentStatus, 'partial');
    expect(updated.paidAmount, 15);
    expect(updated.balanceDue, 25);

    final allocation = await db.customSelect(
      """
      SELECT vouchers.amount AS cash_amount, vouchers.discount,
             vouchers.supplier_id, allocations.amount AS allocated_cash,
             allocations.reference_amount
      FROM payment_vouchers vouchers
      JOIN payment_allocations allocations
        ON allocations.voucher_type = 'payment'
       AND allocations.voucher_id = vouchers.id
      WHERE vouchers.idempotency_key = ?
        AND allocations.reference_type = 'purchase'
        AND allocations.reference_id = ?
        AND allocations.status = 'active' AND allocations.deleted_at = ''
      """,
      variables: <Variable<Object>>[
        const Variable<String>(acceptedKey),
        Variable<String>(purchase.id),
      ],
    ).getSingle();
    expect(allocation.read<double>('cash_amount'), 12);
    expect(allocation.read<double>('discount'), 3);
    expect(allocation.read<String>('supplier_id'), 'audit-initial-payment-supplier');
    expect(allocation.read<double>('allocated_cash'), 12);
    expect(allocation.read<double>('reference_amount'), 15);
    expect((await BusinessSqliteStore.readPurchases(db)).single.balanceDue, 25);
  });

  test('a late purchase settlement journal fault rolls back the allocation',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedPurchaseProduct(store);
    final pending = await _createPurchaseWithFailedInitialPayment(store);
    final db = SqliteMigrationManager.database!;
    const paymentKey = 'audit-late-settlement-journal';

    Future<Purchase> settle() => store.commerce.settlePurchasePayment(
          purchaseId: pending.id,
          amount: 12,
          discount: 3,
          paymentMethod: 'Bank transfer',
          idempotencyKey: paymentKey,
        );

    Future<int> activeAllocations() => _countRows(
          'payment_allocations',
          where: "reference_type = 'purchase' AND reference_id = ? "
              "AND deleted_at = '' AND status = 'active'",
          variables: <Variable<Object>>[Variable<String>(pending.id)],
        );

    Future<int> matchingVouchers() => _countRows(
          'payment_vouchers',
          where: 'idempotency_key = ?',
          variables: const <Variable<Object>>[Variable<String>(paymentKey)],
        );

    await db.customStatement('''
      CREATE TEMP TRIGGER audit_fail_purchase_settlement_journal
      BEFORE INSERT ON journal_entries
      WHEN NEW.reference_type = 'payment_voucher'
      BEGIN
        SELECT RAISE(ABORT, 'audit late settlement journal failure');
      END
    ''');
    try {
      await expectLater(
        settle(),
        throwsA(predicate<Object>(
          (error) => error.toString().contains('audit late settlement journal failure'),
        )),
      );
      final unchanged = (await BusinessSqliteStore.readPurchases(db)).single;
      expect(unchanged.id, pending.id);
      expect(unchanged.paymentStatus, 'credit');
      expect(unchanged.paidAmount, 0);
      expect(unchanged.balanceDue, 40);
      expect(unchanged.postedSnapshot!.totals.paid, 0);
      expect(await activeAllocations(), 0);
      expect(await matchingVouchers(), 0);
      expect(
        await _countRows('journal_entries', where: "reference_type = 'payment_voucher'"),
        0,
      );
      expect(
        await _countRows('sync_events',
            where: "entity_type = 'purchase' AND entity_id = ? "
                "AND operation = 'payment_cache_update'",
            variables: <Variable<Object>>[Variable<String>(pending.id)]),
        0,
      );
      expect(await store.inventory.totalStockFromSqlite('audit-initial-payment-product'), 10);
    } finally {
      await db.customStatement('DROP TRIGGER audit_fail_purchase_settlement_journal');
    }

    final recovered = await settle();
    expect(recovered.paidAmount, 15);
    expect(recovered.balanceDue, 25);
    expect(await activeAllocations(), 1);
    expect(await matchingVouchers(), 1);
    expect(
      await _countRows('journal_entries', where: "reference_type = 'payment_voucher'"),
      1,
    );
  });

  test('reversing an allocated supplier voucher restores the open purchase debt',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedPurchaseProduct(store);
    final original = await _createPurchaseWithFailedInitialPayment(store);
    final db = SqliteMigrationManager.database!;
    const paymentKey = 'audit-purchase-settlement-reversal';

    final paid = await store.commerce.settlePurchasePayment(
      purchaseId: original.id,
      amount: 12,
      discount: 3,
      paymentMethod: 'Bank transfer',
      idempotencyKey: paymentKey,
    );
    expect(paid.balanceDue, 25);
    final voucher = await db.customSelect(
      'SELECT id FROM payment_vouchers WHERE idempotency_key = ?',
      variables: const [Variable<String>(paymentKey)],
    ).getSingle();
    final voucherId = voucher.read<String>('id');
    final journal = await db.customSelect(
      "SELECT id FROM journal_entries WHERE reference_type = 'payment_voucher' "
      "AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
      variables: [Variable<String>(voucherId)],
    ).getSingle();

    Future<bool> reverse() => PaymentVoucherService(db).reversePaymentVoucher(
          voucherId: voucherId,
          reason: 'Incorrect purchase settlement',
        );
    expect(await reverse(), isTrue);
    expect(await reverse(), isFalse);
    final unpaid = (await BusinessSqliteStore.readPurchases(db)).single;
    expect(unpaid.id, original.id);
    expect(unpaid.paidAmount, 0);
    expect(unpaid.balanceDue, 40);
    expect(await store.inventory.totalStockFromSqlite('audit-initial-payment-product'), 10);
    final reversed = await db.customSelect(
      '''
      SELECT voucher.status AS voucher_status, voucher.reversal_reason,
             allocation.status AS allocation_status, allocation.reference_amount
      FROM payment_vouchers voucher
      JOIN payment_allocations allocation ON voucher.id = allocation.voucher_id
      WHERE voucher.id = ? AND allocation.reference_id = ?
        AND allocation.allocation_kind = 'allocation'
      ''',
      variables: [Variable<String>(voucherId), Variable<String>(original.id)],
    ).getSingle();
    expect(reversed.data, {
      'voucher_status': 'reversed',
      'reversal_reason': 'Incorrect purchase settlement',
      'allocation_status': 'reversed',
      'reference_amount': 15,
    });

    final compensation = await db.customSelect(
      '''
      SELECT lines.account_id, lines.debit, lines.credit
      FROM journal_entries reverse_entry
      JOIN journal_lines lines ON lines.entry_id = reverse_entry.id
      WHERE reverse_entry.reversed_entry_id = ?
        AND reverse_entry.status = 'posted' AND reverse_entry.deleted_at = ''
      ORDER BY lines.line_no
      ''',
      variables: [Variable<String>(journal.read<String>('id'))],
    ).get();
    expect(compensation.map((line) => (
      line.read<String>('account_id'),
      line.read<double>('debit'),
      line.read<double>('credit'),
    )), [
      ('acc_suppliers', 0, 15),
      ('acc_bank', 12, 0),
      ('acc_supplier_settlement_discount', 3, 0),
    ]);
  });
}
