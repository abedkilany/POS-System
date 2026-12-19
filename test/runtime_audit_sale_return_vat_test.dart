import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/tax_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setStandardVatRate(AppStore store, double rate, int version) async {
  final profile = store.runtime.profile;
  await store.runtime.updateStoreProfile(
    profile.copyWith(
      taxProfiles: <TaxProfile>[
        for (final tax in profile.taxProfiles)
          if (tax.id == TaxProfile.standardId)
            tax.copyWith(ratePercent: rate)
          else
            tax,
      ],
      defaultTaxProfileId: TaxProfile.standardId,
      taxConfigurationVersion: version,
    ),
  );
}

Future<List<Map<String, Object?>>> _returnJournalLines(String referenceId) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT jl.account_id, jl.debit, jl.credit
    FROM journal_lines jl
    INNER JOIN journal_entries je ON je.id = jl.entry_id
    WHERE je.reference_type = 'sale_return' AND je.reference_id = ?
      AND je.status = 'posted' AND je.deleted_at = ''
    ORDER BY jl.line_no
    ''',
    variables: <Variable<Object>>[Variable<String>(referenceId)],
  ).get();
  return rows
      .map((row) => Map<String, Object?>.from(row.data))
      .toList(growable: false);
}

double _journalAmount(
  List<Map<String, Object?>> lines,
  String accountId,
  String side,
) =>
    lines
        .where((line) => line['account_id']?.toString() == accountId)
        .fold<double>(
          0,
          (sum, line) => sum + (line[side] as num).toDouble(),
        );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'sale return reverses original VAT after the current tax rate changes',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support
            .phase5Product(
              id: 'audit-return-vat-product',
              code: 'AUD-RETURN-VAT',
              stock: 0,
              price: 55,
              cost: 20,
            )
            .copyWith(taxProfileId: TaxProfile.standardId),
      );
      await store.commerce.createPurchase(
        supplierId: 'audit-return-vat-supplier',
        supplierName: 'Audit return VAT supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'audit-return-vat-product',
            productName: 'Taxed product',
            quantity: 5,
            unitCost: 20,
          ),
        ],
      );
      await _setStandardVatRate(store, 10, 1);

      final sale = await store.commerce.createSale(
        customerId: 'audit-return-vat-customer',
        customerName: 'Audit return VAT customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'audit-return-vat-product',
            productName: 'Taxed product',
            quantity: 2,
            unitPrice: 55,
          ),
        ],
      );
      expect(sale.postedSnapshot, isNotNull);
      expect(sale.postedSnapshot!.totals.tax, closeTo(10, 0.0001));
      expect(sale.postedSnapshot!.totals.grandTotal, closeTo(110, 0.0001));
      expect(
        await store.inventory.totalStockFromSqlite('audit-return-vat-product'),
        3,
      );

      await _setStandardVatRate(store, 20, 2);
      final creditNote = await store.commerce.returnSale(
        sale.id,
        returnedQuantities: const <String, double>{
          'audit-return-vat-product': 1,
        },
      );

      expect(creditNote.amount, closeTo(55, 0.0001));
      expect(creditNote.postedSnapshot, isNotNull);
      expect(creditNote.postedSnapshot!.lines.single.taxableBase, 50);
      expect(creditNote.postedSnapshot!.lines.single.taxAmount, 5);
      expect(creditNote.postedSnapshot!.lines.single.taxRate, 10);
      expect(creditNote.postedSnapshot!.totals.tax, closeTo(5, 0.0001));
      expect(
        await store.inventory.totalStockFromSqlite('audit-return-vat-product'),
        4,
      );

      final lines = await _returnJournalLines(creditNote.id);
      final salesReturns =
          await AccountingService.resolveAccountRole('sales_returns');
      final salesTax =
          await AccountingService.resolveAccountRole('sales_tax');
      final receivables =
          await AccountingService.resolveAccountRole('accounts_receivable');
      final inventory =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      final cogs = await AccountingService.resolveAccountRole('cogs');

      expect(_journalAmount(lines, salesReturns, 'debit'), 50);
      expect(_journalAmount(lines, salesTax, 'debit'), 5);
      expect(_journalAmount(lines, receivables, 'credit'), 55);
      expect(_journalAmount(lines, inventory, 'debit'), 20);
      expect(_journalAmount(lines, cogs, 'credit'), 20);

      await store.accounting.refreshFromSqlite();
      expect(
        store.accounting.accountBalance(
          'customer',
          'audit-return-vat-customer',
        ),
        closeTo(55, 0.0001),
      );
    },
  );

  test(
    'discounted taxed return preserves the frozen tax and discount allocation',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support
            .phase5Product(
              id: 'audit-return-vat-discount-product',
              code: 'AUD-RETURN-VAT-DISC',
              stock: 0,
              price: 55,
              cost: 20,
            )
            .copyWith(taxProfileId: TaxProfile.standardId),
      );
      await store.commerce.createPurchase(
        supplierId: 'audit-return-vat-discount-supplier',
        supplierName: 'Audit return VAT discount supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'audit-return-vat-discount-product',
            productName: 'Discounted taxed product',
            quantity: 5,
            unitCost: 20,
          ),
        ],
      );
      await _setStandardVatRate(store, 10, 1);

      final sale = await store.commerce.createSale(
        customerId: 'audit-return-vat-discount-customer',
        customerName: 'Audit return VAT discount customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        discount: 11,
        items: const <SaleItem>[
          SaleItem(
            productId: 'audit-return-vat-discount-product',
            productName: 'Discounted taxed product',
            quantity: 2,
            unitPrice: 55,
          ),
        ],
      );
      expect(sale.postedSnapshot, isNotNull);
      expect(sale.postedSnapshot!.totals.discount, 11);
      expect(sale.postedSnapshot!.totals.tax, 9);
      expect(sale.postedSnapshot!.totals.grandTotal, 99);

      await _setStandardVatRate(store, 20, 2);
      final creditNote = await store.commerce.returnSale(
        sale.id,
        returnedQuantities: const <String, double>{
          'audit-return-vat-discount-product': 1,
        },
      );

      expect(creditNote.amount, closeTo(49.5, 0.0001));
      expect(creditNote.postedSnapshot, isNotNull);
      expect(creditNote.postedSnapshot!.totals.discount, 5.5);
      expect(creditNote.postedSnapshot!.totals.tax, 4.5);
      expect(creditNote.postedSnapshot!.lines.single.lineDiscount, 5.5);
      expect(creditNote.postedSnapshot!.lines.single.taxableBase, 45);
      expect(creditNote.postedSnapshot!.lines.single.taxAmount, 4.5);
      expect(creditNote.postedSnapshot!.lines.single.taxRate, 10);
      expect(
        await store.inventory.totalStockFromSqlite(
          'audit-return-vat-discount-product',
        ),
        4,
      );

      final lines = await _returnJournalLines(creditNote.id);
      final salesReturns =
          await AccountingService.resolveAccountRole('sales_returns');
      final salesTax =
          await AccountingService.resolveAccountRole('sales_tax');
      final receivables =
          await AccountingService.resolveAccountRole('accounts_receivable');
      final inventory =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      final cogs = await AccountingService.resolveAccountRole('cogs');
      expect(_journalAmount(lines, salesReturns, 'debit'), 45);
      expect(_journalAmount(lines, salesTax, 'debit'), 4.5);
      expect(_journalAmount(lines, receivables, 'credit'), 49.5);
      expect(_journalAmount(lines, inventory, 'debit'), 20);
      expect(_journalAmount(lines, cogs, 'credit'), 20);

      await store.accounting.refreshFromSqlite();
      expect(
        store.accounting.accountBalance(
          'customer',
          'audit-return-vat-discount-customer',
        ),
        closeTo(49.5, 0.0001),
      );
    },
  );
}
