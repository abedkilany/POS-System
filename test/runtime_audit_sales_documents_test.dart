import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('Customer and supplier record behavior', () {
    late AppStore store;

    setUp(() async {
      store = await support.readyPhase5SqliteStore();
    });

    tearDown(() async {
      await support.shutdownPhase5SqliteStoreForTesting();
    });

    test(
      'customer edits trim names, update contact fields, and reject blank or duplicate names',
      () async {
        await store.commerce.addOrUpdateCustomer(
          Customer(
            id: 'audit-customer-1',
            name: '  North Market  ',
            phone: '111',
            address: 'Old Street',
          ),
        );
        var customer = store.commerce.customers
            .singleWhere((item) => item.id == 'audit-customer-1');
        expect(customer.name, 'North Market');

        await store.commerce.addOrUpdateCustomer(
          customer.copyWith(
            name: '  North Market Foods ',
            phone: '222',
            address: 'New Street',
          ),
        );
        customer = store.commerce.customers
            .singleWhere((item) => item.id == 'audit-customer-1');
        expect(customer.name, 'North Market Foods');
        expect(customer.phone, '222');
        expect(customer.address, 'New Street');

        await expectLater(
          store.commerce.addOrUpdateCustomer(
            Customer(
              id: 'audit-customer-blank',
              name: '   ',
              phone: '',
              address: '',
            ),
          ),
          throwsArgumentError,
        );
        await expectLater(
          store.commerce.addOrUpdateCustomer(
            Customer(
              id: 'audit-customer-duplicate',
              name: ' north market foods ',
              phone: '',
              address: '',
            ),
          ),
          throwsArgumentError,
        );
      },
    );

    test(
      'supplier edits trim names, update contact fields, and reject blank or duplicate names',
      () async {
        await store.commerce.addOrUpdateSupplier(
          Supplier(
            id: 'audit-supplier-1',
            name: '  Harbor Imports  ',
            phone: '333',
            address: 'Old Wharf',
            notes: 'Initial note',
          ),
        );
        var supplier = store.commerce.suppliers
            .singleWhere((item) => item.id == 'audit-supplier-1');
        expect(supplier.name, 'Harbor Imports');

        await store.commerce.addOrUpdateSupplier(
          supplier.copyWith(
            name: '  Harbor Wholesale ',
            phone: '444',
            address: 'New Wharf',
            notes: 'Updated note',
          ),
        );
        supplier = store.commerce.suppliers
            .singleWhere((item) => item.id == 'audit-supplier-1');
        expect(supplier.name, 'Harbor Wholesale');
        expect(supplier.phone, '444');
        expect(supplier.address, 'New Wharf');
        expect(supplier.notes, 'Updated note');

        await expectLater(
          store.commerce.addOrUpdateSupplier(
            Supplier(
              id: 'audit-supplier-blank',
              name: '  ',
              phone: '',
              address: '',
              notes: '',
            ),
          ),
          throwsArgumentError,
        );
        await expectLater(
          store.commerce.addOrUpdateSupplier(
            Supplier(
              id: 'audit-supplier-duplicate',
              name: ' harbor wholesale ',
              phone: '',
              address: '',
              notes: '',
            ),
          ),
          throwsArgumentError,
        );
      },
    );
  });

  group('Customer and supplier report source contracts', () {
    test(
      'customer and supplier account statement buttons route the matching ledger into the date-bounded PDF',
      () {
        final customerPage = _source('lib/features/customers/customers_page.dart');
        final supplierPage = _source('lib/features/suppliers/suppliers_page.dart');
        final statement = _source('lib/features/accounts/account_statement_actions.dart');

        expect(customerPage, contains('printAccountStatementForAccount('));
        expect(customerPage, contains("accountType: 'customer'"));
        expect(supplierPage, contains('printAccountStatementForAccount('));
        expect(supplierPage, contains("accountType: 'supplier'"));
        expect(statement, contains('store.accounting.transactionsForAccount(accountType, accountId)'));
        expect(statement, contains('AccountStatementPdfService.printAccountStatement('));
        expect(statement, contains('from: _startOfDay(range.start)'));
        expect(statement, contains('to: _endOfDay(range.end)'));
        expect(statement, contains('if (range == null || !context.mounted) return;'));
      },
    );

    test(
      'unpaid customer report excludes walk-in and zero balances and sorts due balances before PDF output',
      () {
        final page = _source('lib/features/customers/customers_page.dart');
        final pdf = _source('lib/core/services/customer_receivables_pdf_service.dart');

        expect(page, contains('if (_printingReceivables) return;'));
        expect(page, contains('LocalDatabaseService.queryCustomersFromSqlite('));
        expect(page, contains("accountBalance('customer', customer.id)"));
        expect(page, contains('customer.balance > 0.0001'));
        expect(page, contains('b.balance.compareTo(a.balance)'));
        expect(page, contains('CustomerReceivablesPdfService.print('));
        expect(pdf, contains('final total = customers.fold<double>'));
        expect(pdf, contains("'Amount due'"));
      },
    );
  });

  group('Sales cart and document source contracts', () {
    test(
      'holding a sale cart checks selling access and persists the named cart before clearing the draft',
      () {
        final source = _source('lib/features/sales/sales_page_held_carts_scanner.dart');

        expect(source, contains('Future<bool> _holdCurrentCart() async'));
        expect(source, contains('if (!widget.store.security.canSell) return false;'));
        expect(source, contains('if (_cart.isEmpty) return false;'));
        expect(source, contains('final trimmedName ='));
        expect(source, contains('items: _cart.map(_HeldSaleItem.fromDraft).toList()'));
        expect(source, contains('_heldCarts.insert(0, cart);'));
        expect(source, contains('_saleCart.clear();'));
        expect(source, contains('await _saveHeldSaleCarts();'));
        expect(source, contains('jsonEncode(_heldCarts.map((cart) => cart.toJson()).toList())'));
      },
    );

    test(
      'invoice save obeys print preferences and routes a confirmed print through the invoice action handler',
      () {
        final source = _source('lib/features/sales/sales_page_sale_return_save.dart');

        expect(source, contains('Future<bool> _confirmInvoicePrintAfterSave() async'));
        expect(source, contains('LogicalKeyboardKey.enter'));
        expect(source, contains('LogicalKeyboardKey.escape'));
        expect(source, contains('printSettings.askBeforeSalesInvoicePrint'));
        expect(source, contains('printSettings.printSalesInvoiceAfterSave'));
        expect(source, contains('InvoicePdfService.printInvoice('));
        expect(source, contains('_handleInvoiceAction(() => InvoicePdfService.printInvoice('));
      },
    );

    test(
      'quick product grid edit saves, discards, and restores a snapshot with persisted page data',
      () {
        final source = _source('lib/features/sales/sales_page_quick_products.dart');

        expect(source, contains('_quickPagesEditSnapshot ??= _cloneQuickPages(_quickPages)'));
        expect(source, contains('void _saveQuickGridEditing()'));
        expect(source, contains('void _cancelQuickGridEditing()'));
        expect(source, contains('..clear()'));
        expect(source, contains('..addAll(_cloneQuickPages(snapshot))'));
        expect(source, contains('_quickGridHasUnsavedChanges'));
        expect(source, contains("if (result == 'save')"));
        expect(source, contains("if (result == 'discard')"));
        expect(source, contains('Future<void> _saveQuickProductPages()'));
        expect(source, contains('jsonEncode(_quickPages.map((page) => page.toJson()).toList())'));
        expect(source, contains('slots: List.generate(12, (index)'));
      },
    );

    test(
      'deleting a held sale cart removes only the selected cart and saves the new list',
      () {
        final source = _source('lib/features/sales/sales_page_held_carts_scanner.dart');

        expect(source, contains('Future<void> _deleteHeldCart(_HeldSaleCart heldCart) async'));
        expect(source, contains('_heldCarts.removeWhere((cart) => cart.id == heldCart.id)'));
        expect(source, contains('await _saveHeldSaleCarts();'));
        expect(source, contains('await _deleteHeldCart(cart);'));
        expect(source, contains('setDialogState(() {});'));
      },
    );

    test(
      'sharing a sale invoice requires export permission and invokes the PDF share service',
      () {
        final source = _source('lib/features/sales/sales_page_invoice_workflows.dart');

        expect(source, contains('AppPermission.salesExport'));
        expect(source, contains('InvoicePdfService.shareInvoice('));
        expect(source, contains('sale: sale,'));
        expect(source, contains('profile: widget'));
        expect(source, contains('label: Text(tr.text(\'share_pdf\'))'));
      },
    );

    test(
      'printing a sales return requires print permission and passes the selected credit note',
      () {
        final source = _source('lib/features/sales/sales_page_credit_notes_returns.dart');

        expect(source, contains('AppPermission.salesPrint'));
        expect(source, contains('InvoicePdfService.printSaleReturn('));
        expect(source, contains('creditNote: note,'));
        expect(source, contains('profile: widget.store.runtime.profile'));
      },
    );
  });

  group('Quotation and delivery-note source contracts', () {
    test(
      'quotation print includes customer, status, item lines, and currency-aware total',
      () {
        final source = _source('lib/features/sales/quotations_page.dart');

        expect(source, contains('Future<void> _printQuotation(SaleQuotation quotation) async'));
        expect(source, contains('SimpleReportPdfService.printReport('));
        expect(source, contains('PrintDocumentKeys.quotation'));
        expect(source, contains("tr.text('customer')"));
        expect(source, contains('quotation.items'));
        expect(source, contains('quotation.total.toStringAsFixed(2)'));
        expect(source, contains('quotation.invoiceCurrency'));
      },
    );

    test(
      'quotation draft line removal updates the editable item list and recalculated total',
      () {
        final source = _source('lib/features/sales/quotations_page.dart');

        expect(source, contains('onPressed: () => setState(() => _items.remove(item))'));
        expect(source, contains('double get _total'));
        expect(source, contains('_items.fold<double>'));
      },
    );

    test(
      'delivery-note print includes customer, invoice, status, and item details',
      () {
        final source = _source('lib/features/sales/delivery_notes_page.dart');

        expect(source, contains('Future<void> _printNote(DeliveryNote note) async'));
        expect(source, contains('PrintDocumentKeys.deliveryNote'));
        expect(source, contains("tr.text('customer')"));
        expect(source, contains("tr.text('invoice')"));
        expect(source, contains('_statusLabel(tr, note.status)'));
        expect(source, contains('...note.items.map((item)'));
      },
    );
  });

  group('Purchase dialog and workstation source contracts', () {
    test(
      'purchase printing is permission-gated and passes the selected purchase to PDF output',
      () {
        final page = _source('lib/features/purchases/purchases_page.dart');
        final actions = _source('lib/features/purchases/purchases_page_methods_02.dart');

        expect(actions, contains('AppPermission.purchasesPrint'));
        expect(actions, contains('_printPurchase(context, purchase)'));
        expect(actions, contains('Future<void> _printPurchase(BuildContext context, Purchase purchase) async'));
        expect(actions, contains('PurchasePdfService.printPurchase('));
        expect(actions, contains('purchase: purchase,'));
        expect(actions, contains("tr.text('pdf_action_failed')"));
      },
    );

    test(
      'adding a purchase line rejects invalid quantities and costs and converts eligible values',
      () {
        final source = _source('lib/features/purchases/purchases_page_dialog_actions_02.dart');

        expect(source, contains('bool addPurchaseLine(Product product, ProductSaleUnit unit'));
        expect(source, contains('if (qty <= 0)'));
        expect(source, contains('if (enteredCost < 0)'));
        expect(source, contains('if (unit.conversionToBase <= 0)'));
        expect(source, contains('!product.allowsDecimalQuantity && qty % 1 != 0'));
        expect(source, contains('product.expiryTrackingEnabled && selectedExpiryDate == null'));
        expect(source, contains('toUsdReferencePrice(enteredCost, currency, widget.store.runtime.profile)'));
        expect(source, contains('quantity: qty * unit.conversionToBase'));
      },
    );

    test(
      'editing a purchase line validates the replacement and commits only after the edit sheet returns',
      () {
        final source = _source('lib/features/purchases/purchases_page_dialog_actions_01.dart');

        expect(source, contains('Future<void> editPurchaseLine('));
        expect(source, contains('final updated = await showModalBottomSheet<PurchaseItem>('));
        expect(source, contains('editUnit.conversionToBase <= 0'));
        expect(source, contains('toUsdReferencePrice('));
        expect(source, contains('final index = items.indexOf(item)'));
        expect(source, contains('if (index >= 0) setDialogState(() => items[index] = updated)'));
      },
    );

    test(
      'removing a purchase line removes only that draft item',
      () {
        final source = _source('lib/features/purchases/purchases_page_dialog_ui.dart');

        expect(source, contains('Widget lineActions(PurchaseItem item)'));
        expect(source, contains('items.remove(item)'));
      },
    );

    test(
      'purchase workstation cart clears only after confirmation',
      () {
        final source = _source('lib/features/purchases/purchase_workstation_page.dart');

        expect(source, contains('Future<void> _confirmClearCart() async'));
        expect(source, contains('if (_cart.isEmpty) return;'));
        expect(source, contains('onPressed: () => Navigator.pop(context, false)'));
        expect(source, contains('onPressed: () => Navigator.pop(context, true)'));
        expect(source, contains('if (accepted == true && mounted) setState(_cart.clear)'));
      },
    );

    test(
      'duplicating a purchase opens an editable template and saves it as a new draft',
      () {
        final page = _source('lib/features/purchases/purchases_page.dart');
        final methods = _source('lib/features/purchases/purchases_page_methods_02.dart');
        final actions = _source('lib/features/purchases/purchases_page_dialog_actions_02.dart');

        expect(page, contains('onDuplicate: widget.store.security.canManagePurchases'));
        expect(page, contains('_openPurchaseDialog(parentContext,'));
        expect(page, contains('template: purchase'));
        expect(methods, contains('final source = editPurchase ?? template'));
        expect(methods, contains('List<PurchaseItem>.of(source.items)'));
        expect(actions, contains('template == null'));
        expect(actions, contains("'duplicate_purchase_saved_as_draft'"));
      },
    );
  });
}
