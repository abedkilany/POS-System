import 'package:flutter/material.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/services/local_database_service.dart';
import 'package:ventio/core/contracts/application_session.dart';
import '../../models/customer.dart';
import '../../models/product.dart';
import '../../models/sale_item.dart';
import '../../models/sale_quotation.dart';
import '../../models/print_settings.dart';
import '../../widgets/empty_state_card.dart';
import '../../core/services/simple_report_pdf_service.dart';

class QuotationsPage extends StatefulWidget {
  const QuotationsPage({super.key, required this.store});

  final ApplicationSession store;

  @override
  State<QuotationsPage> createState() => _QuotationsPageState();
}

class _QuotationsPageState extends State<QuotationsPage> {
  late Future<void> _dataFuture;

  void _handleStoreChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_handleStoreChanged);
    _dataFuture = widget.store.commerce.ensureQuotationsLoaded();
  }

  @override
  void didUpdateWidget(covariant QuotationsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_handleStoreChanged);
      widget.store.addListener(_handleStoreChanged);
      _dataFuture = widget.store.commerce.ensureQuotationsLoaded();
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_handleStoreChanged);
    super.dispose();
  }

  Future<void> _createQuotation() async {
    if (!widget.store.security.canManageQuotations) return;
    final tr = AppLocalizations.of(context);
    final result = await showDialog<_QuotationDraft>(
      context: context,
      builder: (context) => _QuotationDialog(store: widget.store),
    );
    if (result == null) {
      return;
    }
    try {
      await widget.store.commerce.createSaleQuotation(
        customerName: result.customerName,
        customerId: result.customerId,
        items: result.items,
        discount: result.discount,
        invoiceCurrency: result.invoiceCurrency,
        note: result.note,
        validUntil: null,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr.text('quotation_saved'))));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _convertQuotation(SaleQuotation quotation) async {
    if (!widget.store.security.canManageQuotations) return;
    final tr = AppLocalizations.of(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr.text('convert_quotation')),
        content: Text(tr.format('convert_quotation_question',
            {'quotationNo': quotation.quotationNo})),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr.text('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr.text('convert'))),
        ],
      ),
    );
    if (confirm != true) {
      return;
    }
    try {
      final sale = await widget.store.commerce.convertSaleQuotationToSale(quotation.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(tr.format(
                  'quotation_invoice_created', {'invoiceNo': sale.invoiceNo}))),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _deleteQuotation(SaleQuotation quotation) async {
    if (!widget.store.security.canManageQuotations) return;
    final tr = AppLocalizations.of(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr.text('delete_quotation')),
        content: Text(tr.format('delete_quotation_question',
            {'quotationNo': quotation.quotationNo})),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr.text('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr.text('delete'))),
        ],
      ),
    );
    if (confirm == true) {
      await widget.store.commerce.deleteSaleQuotation(quotation.id);
    }
  }

  Future<void> _printQuotation(SaleQuotation quotation) async {
    final tr = AppLocalizations.of(context);
    await SimpleReportPdfService.printReport(
      context: context,
      profile: widget.store.runtime.profile,
      documentKey: PrintDocumentKeys.quotation,
      title: '${tr.text('quotations')} ${quotation.quotationNo}',
      arabic: tr.locale.languageCode == 'ar',
      lines: [
        '${tr.text('customer')}: ${quotation.customerName}',
        '${tr.text('status')}: ${_localizedStatus(tr, quotation.status)}',
        ...quotation.items
            .map((item) => '${item.productName} • ${item.quantity}'),
        '${tr.text('total')}: ${quotation.total.toStringAsFixed(2)} ${quotation.invoiceCurrency}',
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = AppLocalizations.of(context);
    if (!widget.store.security.canViewQuotations) {
      return _AccessDeniedScaffold(
        title: tr.text('quotations'),
        message: tr.text('no_access_quotation_records'),
      );
    }
    return FutureBuilder<void>(
      future: _dataFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        final quotations = widget.store.commerce.saleQuotations;
        return Scaffold(
          appBar: AppBar(
            title: Text(tr.text('quotations')),
            actions: [
              IconButton(
                onPressed:
                    widget.store.security.canManageQuotations ? _createQuotation : null,
                icon: const Icon(Icons.add),
                tooltip: tr.text('new_quotation'),
              )
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed:
                widget.store.security.canManageQuotations ? _createQuotation : null,
            icon: const Icon(Icons.add),
            label: Text(tr.text('new_quotation')),
          ),
          body: quotations.isEmpty
              ? EmptyStateCard(
                  icon: Icons.request_quote_outlined,
                  title: tr.text('no_quotations'),
                  subtitle: tr.text('no_quotations_desc'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: quotations.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final quotation = quotations[index];
                    return Card(
                      child: ListTile(
                        leading: Icon(quotation.isConverted
                            ? Icons.check_circle_outline
                            : Icons.request_quote_outlined),
                        title: Text(
                            '${quotation.quotationNo} • ${quotation.customerName}'),
                        subtitle: Text(
                            '${_localizedStatus(tr, quotation.status)} • ${quotation.items.length} ${tr.text('items')} • ${quotation.total.toStringAsFixed(2)} ${quotation.invoiceCurrency}'),
                        trailing: Wrap(
                          spacing: 8,
                          children: [
                            IconButton(
                              tooltip: tr.text('print'),
                              onPressed: () => _printQuotation(quotation),
                              icon: const Icon(Icons.print_outlined),
                            ),
                            IconButton(
                              tooltip: tr.text('convert_to_sale'),
                              onPressed: quotation.isConverted ||
                                      !widget.store.security.canManageQuotations
                                  ? null
                                  : () => _convertQuotation(quotation),
                              icon: const Icon(Icons.receipt_long),
                            ),
                            IconButton(
                              tooltip: tr.text('delete'),
                              onPressed: quotation.isConverted ||
                                      !widget.store.security.canManageQuotations
                                  ? null
                                  : () => _deleteQuotation(quotation),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

class _AccessDeniedScaffold extends StatelessWidget {
  const _AccessDeniedScaffold({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 42),
                  const SizedBox(height: 12),
                  Text(title,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(message, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _localizedStatus(AppLocalizations tr, String status) {
  switch (status.toLowerCase()) {
    case 'draft':
      return tr.text('draft');
    case 'converted':
      return tr.text('converted');
    case 'cancelled':
      return tr.text('cancelled');
    default:
      return status;
  }
}

class _QuotationDraft {
  const _QuotationDraft(
      {required this.customerName,
      required this.customerId,
      required this.items,
      required this.discount,
      required this.invoiceCurrency,
      required this.note});
  final String customerName, customerId, invoiceCurrency, note;
  final List<SaleItem> items;
  final double discount;
}

class _QuotationDialog extends StatefulWidget {
  const _QuotationDialog({required this.store});
  final ApplicationSession store;

  @override
  State<_QuotationDialog> createState() => _QuotationDialogState();
}

class _QuotationDialogState extends State<_QuotationDialog> {
  String _customerId = CommerceDefaults.walkInCustomerId;
  String _invoiceCurrency = 'USD';
  final TextEditingController _discountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final List<SaleItem> _items = [];
  Future<void>? _optionsFuture;
  List<Customer> _customers = const <Customer>[];
  Map<String, Customer> _customerById = const <String, Customer>{};
  List<DropdownMenuItem<String>> _customerItems =
      const <DropdownMenuItem<String>>[];
  List<Product> _products = const <Product>[];
  Map<String, Product> _productById = const <String, Product>{};
  List<DropdownMenuItem<String>> _productItems =
      const <DropdownMenuItem<String>>[];
  final Set<String> _appliedAddProductIntentIds = <String>{};
  int _addProductIntentSequence = 0;

  @override
  void initState() {
    super.initState();
    _optionsFuture = _loadOptions();
  }

  Future<void> _loadOptions() async {
    final sqliteCustomers = await LocalDatabaseService.queryCustomersFromSqlite(
      limit: 250,
      includeWalkIn: true,
    );
    final sqliteProducts = await LocalDatabaseService.queryProductsFromSqlite(
      limit: 250,
      activeOnly: true,
    );
    final customers = sqliteCustomers?.items ??
        <Customer>[widget.store.commerce.walkInCustomer, ...widget.store.commerce.customers];
    final products = sqliteProducts?.items ?? widget.store.catalog.products;
    if (!mounted) return;
    setState(() {
      _customers = customers;
      _customerById = {
        for (final customer in _customers) customer.id: customer
      };
      if (!_customerById.containsKey(_customerId)) {
        _customerId = CommerceDefaults.walkInCustomerId;
      }
      _customerItems = [
        for (final customer in _customers)
          DropdownMenuItem(
            value: customer.id,
            child: Text(customer.name),
          ),
      ];
      _products = products;
      _productById = {for (final product in _products) product.id: product};
      _productItems = [
        for (final product in _products)
          DropdownMenuItem(
            value: product.id,
            child: Text(product.name),
          ),
      ];
    });
  }

  @override
  void dispose() {
    _discountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _addProduct(Product product, {required String operationId}) {
    if (!_appliedAddProductIntentIds.add(operationId)) return;
    final existingIndex =
        _items.indexWhere((item) => item.productId == product.id);
    setState(() {
      if (existingIndex >= 0) {
        final existing = _items[existingIndex];
        _items[existingIndex] = SaleItem(
          productId: existing.productId,
          productName: existing.productName,
          unitPrice: existing.unitPrice,
          quantity: existing.quantity + 1,
          unitCost: existing.unitCost,
          unitName: existing.unitName,
          baseQuantity: existing.effectiveBaseQuantity + 1,
          conversionToBase: existing.conversionToBase,
        );
      } else {
        _items.add(SaleItem(
            productId: product.id,
            productName: product.name,
            unitPrice: widget.store.catalog.defaultProductUsdPrice(product),
            quantity: 1,
            unitCost: product.usdCost,
            unitName: product.unit,
            baseQuantity: 1,
            conversionToBase: 1));
      }
    });
  }

  double get _subtotal =>
      _items.fold<double>(0, (sum, item) => sum + item.lineTotal);
  double get _discount => double.tryParse(_discountController.text.trim()) ?? 0;
  double get _total =>
      (_subtotal - _discount).clamp(0, double.infinity).toDouble();

  @override
  Widget build(BuildContext context) {
    final tr = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(tr.text('new_quotation')),
      content: FutureBuilder<void>(
        future: _optionsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              width: 420,
              height: 160,
              child: Center(child: CircularProgressIndicator.adaptive()),
            );
          }
          return _buildFormContent(context, tr);
        },
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr.text('cancel'))),
        FilledButton(
          onPressed: _items.isEmpty
              ? null
              : () {
                  final customer =
                      _customerById[_customerId] ?? widget.store.commerce.walkInCustomer;
                  Navigator.pop(
                      context,
                      _QuotationDraft(
                          customerName: customer.name,
                          customerId: customer.id,
                          items: List<SaleItem>.from(_items),
                          discount: _discount,
                          invoiceCurrency: _invoiceCurrency,
                          note: _noteController.text));
                },
          child: Text(tr.text('save')),
        ),
      ],
    );
  }

  Widget _buildFormContent(BuildContext context, AppLocalizations tr) {
    final addProductOperationId =
        'quotation-add-${++_addProductIntentSequence}';
    return SizedBox(
      width: 720,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _customerId,
              decoration: InputDecoration(labelText: tr.text('customer')),
              items: _customerItems,
              onChanged: (value) => setState(
                  () => _customerId = value ?? CommerceDefaults.walkInCustomerId),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _invoiceCurrency,
              decoration: InputDecoration(labelText: tr.text('currency')),
              items: const [
                DropdownMenuItem(value: 'USD', child: Text('USD')),
                DropdownMenuItem(value: 'LBP', child: Text('LBP'))
              ],
              onChanged: (value) =>
                  setState(() => _invoiceCurrency = value ?? 'USD'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              decoration: InputDecoration(labelText: tr.text('add_product')),
              items: _productItems,
              onChanged: (value) {
                final product = value == null ? null : _productById[value];
                if (product != null) {
                  _addProduct(product, operationId: addProductOperationId);
                }
              },
            ),
            const SizedBox(height: 12),
            ..._items.map((item) => ListTile(
                  dense: true,
                  title: Text(item.productName),
                  subtitle: Text(
                      '${item.quantity.toStringAsFixed(0)} x ${item.unitPrice.toStringAsFixed(2)}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => setState(() => _items.remove(item)),
                  ),
                )),
            TextField(
                controller: _discountController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr.text('discount')),
                onChanged: (_) => setState(() {})),
            TextField(
                controller: _noteController,
                decoration: InputDecoration(labelText: tr.text('notes'))),
            const SizedBox(height: 12),
            Text(
                '${tr.text('total')}: ${_total.toStringAsFixed(2)} $_invoiceCurrency',
                style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}
