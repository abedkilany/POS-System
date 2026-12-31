import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/tax_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<Map<String, (double, double)>> _postedAmounts(String purchaseId) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT jl.account_id, SUM(jl.debit) AS debit, SUM(jl.credit) AS credit
    FROM journal_entries je
    JOIN journal_lines jl ON jl.entry_id = je.id
    WHERE je.reference_type = 'purchase' AND je.reference_id = ?
      AND je.status = 'posted' AND je.deleted_at = ''
    GROUP BY jl.account_id
    ORDER BY jl.account_id
    ''',
    variables: <Variable<Object>>[Variable<String>(purchaseId)],
  ).get();
  return <String, (double, double)>{
    for (final row in rows)
      row.read<String>('account_id'): (
        (row.data['debit'] as num).toDouble(),
        (row.data['credit'] as num).toDouble(),
      ),
  };
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-ACC016-CALC default VAT rate and profile drive persisted purchase journal amounts',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      const productId = 'm01-w2-acc016-tax-default-product';
      const quantity = 1.0;
      const grossUnitCost = 113.5;
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-ACC016-TAX-DEFAULT',
          name: 'M01 W2 default tax profile purchase item',
          stock: 0,
          cost: grossUnitCost,
        ),
      );
      final productRow = await database.customSelect(
        'SELECT tax_profile_id FROM products WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
        ],
      ).getSingle();
      expect(productRow.read<String>('tax_profile_id'), isEmpty);

      await store.runtime.updateDefaultTaxRatePercent(13.5);
      expect(store.runtime.profile.defaultTaxProfileId, TaxProfile.standardId);
      final taxablePurchase = await store.commerce.createPurchase(
        supplierId: 'm01-w2-acc016-tax-supplier',
        supplierName: 'M01 W2 default tax supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 default tax profile purchase item',
            quantity: quantity,
            unitCost: grossUnitCost,
          ),
        ],
      );

      final profiles = store.runtime.profile.taxProfiles;
      await store.runtime.updateTaxConfiguration(
        profiles: profiles,
        defaultTaxProfileId: TaxProfile.zeroRatedId,
      );
      final zeroRatedPurchase = await store.commerce.createPurchase(
        supplierId: 'm01-w2-acc016-tax-supplier',
        supplierName: 'M01 W2 default tax supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 default tax profile purchase item',
            quantity: quantity,
            unitCost: grossUnitCost,
          ),
        ],
      );

      final inventory =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      final inputVat = await AccountingService.resolveAccountRole('purchase_tax');
      final payables =
          await AccountingService.resolveAccountRole('accounts_payable');
      expect(<String>{inventory, inputVat, payables}, hasLength(3));

      final persistedItems = await database.customSelect(
        'SELECT purchase_id, quantity, unit_cost FROM purchase_items '
        'WHERE purchase_id IN (?, ?) ORDER BY purchase_id',
        variables: <Variable<Object>>[
          Variable<String>(taxablePurchase.id),
          Variable<String>(zeroRatedPurchase.id),
        ],
      ).get();
      expect(persistedItems, hasLength(2));
      for (final item in persistedItems) {
        expect(item.read<double>('quantity'), quantity);
        expect(item.read<double>('unit_cost'), grossUnitCost);
      }

      expect(await _postedAmounts(taxablePurchase.id), <String, (double, double)>{
        inventory: (100.0, 0.0),
        inputVat: (13.5, 0.0),
        payables: (0.0, 113.5),
      });
      expect(await _postedAmounts(zeroRatedPurchase.id), <String, (double, double)>{
        inventory: (113.5, 0.0),
        payables: (0.0, 113.5),
      });
      final purchaseJournals = await database.customSelect(
        '''
        SELECT je.reference_id, COUNT(DISTINCT jl.account_id) AS account_count
        FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'purchase' AND je.status = 'posted'
          AND je.deleted_at = '' AND je.reference_id IN (?, ?)
        GROUP BY je.reference_id
        ''',
        variables: <Variable<Object>>[
          Variable<String>(taxablePurchase.id),
          Variable<String>(zeroRatedPurchase.id),
        ],
      ).get();
      expect(purchaseJournals, hasLength(2));
    },
  );
}
