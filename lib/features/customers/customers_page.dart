// ignore_for_file: curly_braces_in_flow_control_structures

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/services/customer_receivables_pdf_service.dart';
import '../../core/services/local_database_service.dart';
import '../../core/services/print_intent_receipt_service.dart';
import '../../core/services/print_service.dart';
import '../../core/utils/responsive.dart';
import '../../core/utils/revision_cache.dart';
import 'package:ventio/core/contracts/application_session.dart';
import '../../models/customer.dart';
import '../../models/print_settings.dart';
import '../../models/user_role.dart';
import '../accounts/account_ledger_widgets.dart';
import '../accounts/account_statement_actions.dart';
import '../../widgets/app_section_header.dart';
import '../../widgets/empty_state_card.dart';
import '../../widgets/page_data_load_indicator.dart';

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key, required this.store});

  final ApplicationSession store;

  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  String query = '';
  bool _printingReceivables = false;
  bool _acceptedReceivablesReport = false;
  Timer? _customerRevealTimer;
  int _visibleCustomerCount = 100;
  int _customerRevealTargetCount = 0;
  Future<_CustomerQueryResult?>? _customerQueryFuture;
  String _customerQueryFutureKey = '';
  final RevisionKeyCache<List<Customer>> _filteredCustomersCache =
      RevisionKeyCache<List<Customer>>();

  void _handleStoreChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_handleStoreChanged);
  }

  @override
  void dispose() {
    widget.store.removeListener(_handleStoreChanged);
    _customerRevealTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CustomersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_handleStoreChanged);
      widget.store.addListener(_handleStoreChanged);
      _customerQueryFuture = null;
      _customerQueryFutureKey = '';
      _filteredCustomersCache.invalidate();
      _resetCustomerReveal();
    }
  }

  void _resetCustomerReveal() {
    _customerRevealTimer?.cancel();
    _customerRevealTimer = null;
    _visibleCustomerCount = 100;
    _customerRevealTargetCount = 0;
  }

  void _syncCustomerReveal(int totalCount) {
    _customerRevealTargetCount = totalCount;
    if (_visibleCustomerCount > totalCount) {
      _visibleCustomerCount = totalCount;
    }
    if (_visibleCustomerCount >= totalCount) {
      _customerRevealTimer?.cancel();
      _customerRevealTimer = null;
      return;
    }
    _customerRevealTimer ??=
        Timer.periodic(const Duration(milliseconds: 20), (timer) {
      if (!mounted) {
        timer.cancel();
        _customerRevealTimer = null;
        return;
      }
      if (_visibleCustomerCount >= _customerRevealTargetCount) {
        timer.cancel();
        _customerRevealTimer = null;
        return;
      }
      setState(() {
        _visibleCustomerCount = math.min(
          _customerRevealTargetCount,
          _visibleCustomerCount + 100,
        );
      });
      if (_visibleCustomerCount >= _customerRevealTargetCount) {
        timer.cancel();
        _customerRevealTimer = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tr = AppLocalizations.of(context);
    if (!widget.store.security.canViewCustomers) {
      return _AccessDeniedScaffold(
        title: tr.text('customers'),
        message: tr.text('no_access_customer_records'),
      );
    }
    final value = query.trim().toLowerCase();
    if (LocalDatabaseService.canQueryBusinessSqlite) {
      return FutureBuilder<_CustomerQueryResult?>(
        future: _queryCustomersFromSqlite(value),
        builder: (context, snapshot) {
          final result = snapshot.data;
          if (result != null && !snapshot.hasError) {
            return _buildCustomersView(
              context,
              tr,
              customers: result.items,
              totalCount: result.totalCount,
              loading: snapshot.connectionState == ConnectionState.waiting &&
                  result.items.isEmpty,
              onLoadMore: result.hasMore
                  ? () => _loadMoreCustomers(result.totalCount)
                  : null,
            );
          }
          if (snapshot.connectionState == ConnectionState.waiting) {
            return _buildCustomersView(
              context,
              tr,
              customers: const <Customer>[],
              totalCount: 0,
              loading: true,
            );
          }
          return _buildCustomersFromMemory(context, tr, value);
        },
      );
    }
    return _buildCustomersFromMemory(context, tr, value);
  }

  Widget _buildCustomersFromMemory(
    BuildContext context,
    AppLocalizations tr,
    String value,
  ) {
    final customers = _filteredCustomersCache.getOrCompute(
      widget.store.commerce.customersRevision,
      value,
      () => widget.store.commerce.customers.where((customer) {
        final isWalkIn = customer.id == CommerceDefaults.walkInCustomerId ||
            customer.name.trim().toLowerCase() ==
                CommerceDefaults.walkInCustomerName.toLowerCase();
        if (isWalkIn) return false;
        return customer.name.toLowerCase().contains(value) ||
            customer.phone.toLowerCase().contains(value);
      }).toList(growable: false),
    );
    _syncCustomerReveal(customers.length);
    final visibleCustomers = customers
        .take(math.min(_visibleCustomerCount, customers.length))
        .toList(
          growable: false,
        );
    return _buildCustomersView(
      context,
      tr,
      customers: visibleCustomers,
      totalCount: customers.length,
    );
  }

  Future<_CustomerQueryResult?> _queryCustomersFromSqlite(String value) {
    final limit = math.max(1, _visibleCustomerCount);
    final key = '${widget.store.commerce.customersRevision}|$value|$limit';
    if (_customerQueryFuture == null || _customerQueryFutureKey != key) {
      _customerQueryFutureKey = key;
      _customerQueryFuture = () async {
        final page = await LocalDatabaseService.queryCustomersFromSqlite(
          query: value,
          limit: limit,
        );
        if (page == null) return null;
        return _CustomerQueryResult(
          items: page.items,
          totalCount: page.totalCount,
        );
      }();
    }
    return _customerQueryFuture!;
  }

  void _loadMoreCustomers(int totalCount) {
    setState(() {
      _customerRevealTimer?.cancel();
      _customerRevealTimer = null;
      _visibleCustomerCount = math.min(totalCount, _visibleCustomerCount + 100);
    });
  }

  Future<void> _openCustomerPayment(Customer customer) async {
    await showAccountPaymentDialog(
      context: context,
      store: widget.store,
      accountType: 'customer',
      accountId: customer.id,
      accountName: customer.name,
    );
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _printUnpaidCustomerAccounts() async {
    if (_printingReceivables) return;
    setState(() => _printingReceivables = true);
    try {
      var allCustomers = widget.store.commerce.customers;
      if (LocalDatabaseService.canQueryBusinessSqlite) {
        final queriedCustomers = <Customer>[];
        var offset = 0;
        var totalCount = 0;
        do {
          final page = await LocalDatabaseService.queryCustomersFromSqlite(
            limit: 500,
            offset: offset,
          );
          if (page == null) break;
          queriedCustomers.addAll(page.items);
          totalCount = page.totalCount;
          offset += page.items.length;
          if (page.items.isEmpty) break;
        } while (offset < totalCount);
        if (queriedCustomers.isNotEmpty || totalCount == 0) {
          allCustomers = queriedCustomers;
        }
      }
      final report = CustomerReceivablesReport.fromRows(allCustomers
          .where((customer) =>
              customer.id != CommerceDefaults.walkInCustomerId &&
              customer.name.trim().toLowerCase() !=
                  CommerceDefaults.walkInCustomerName.toLowerCase())
          .map((customer) => CustomerReceivableRow(
                name: customer.name,
                phone: customer.phone,
                balance: widget.store.accounting.accountBalance('customer', customer.id),
              ))
          );
      if (!mounted) return;
      final identity = widget.store.runtime.identity;
      final scope = <String, String>{
        'storeId': identity.storeId.trim(),
        'branchId': identity.branchId.trim(),
        'deviceId': identity.deviceId.trim(),
        'actorId': widget.store.security.activeUser?.id ?? '',
        'documentKey': PrintDocumentKeys.customerReceivables,
      };
      final profile = widget.store.runtime.profile;
      final locale = Localizations.localeOf(context);
      final fingerprint = CustomerReceivablesPdfService.intentFingerprint(
        report,
        profile,
        locale,
      );
      var requestId = await PrintIntentReceiptService.requestId(
        scope: scope,
        fingerprint: fingerprint,
      );
      if (!mounted) return;
      if (PrintIntentReceiptService.isAccepted(
        scope: scope,
        requestId: requestId,
        fingerprint: fingerprint,
      )) {
        final reprint = await _confirmReceivablesPrint(
          title: 'Reprint unpaid accounts?',
          message:
              'This report was already accepted by the print service. Reprinting will send it again.',
          acceptLabel: 'Reprint',
        );
        if (!reprint || !mounted) return;
        requestId = await PrintIntentReceiptService.requestId(
          scope: scope,
          fingerprint: fingerprint,
          freshIntent: true,
        );
      }
      while (mounted) {
        final outcome = await CustomerReceivablesPdfService.print(
          context: context,
          report: report,
          profile: profile,
          locale: locale,
          intentScope: scope,
          requestId: requestId,
        );
        if (!mounted) return;
        if (outcome == PrintDispatchOutcome.accepted) {
          setState(() => _acceptedReceivablesReport = true);
          return;
        }
        if (outcome == PrintDispatchOutcome.rejected) {
          final tr = AppLocalizations.of(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr.text('print_failed_before_dispatch'))),
          );
          return;
        }
        final retry = await _confirmReceivablesPrint(
          title: 'Print status unknown',
          message:
              'The printer may have accepted this report. Check the printer before printing again to avoid a duplicate.',
          acceptLabel: 'Print again',
        );
        if (!retry || !mounted) return;
        requestId = await PrintIntentReceiptService.requestId(
          scope: scope,
          fingerprint: fingerprint,
          freshIntent: true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text(AppLocalizations.of(context).text('pdf_action_failed'))),
      );
    } finally {
      if (mounted) setState(() => _printingReceivables = false);
    }
  }

  Future<bool> _confirmReceivablesPrint({
    required String title,
    required String message,
    required String acceptLabel,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(acceptLabel),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Widget _buildCustomersView(
    BuildContext context,
    AppLocalizations tr, {
    required List<Customer> customers,
    required int totalCount,
    bool loading = false,
    VoidCallback? onLoadMore,
  }) {
    final hasLoadMore = onLoadMore != null;
    return Padding(
      padding: VentioResponsive.pageInsets(context),
      child: Column(
        children: [
          AppSectionHeader(
            title: tr.text('customers'),
            subtitle: tr.text('customers_page_desc'),
            action: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                PageDataLoadIndicator(
                  loadedCount: customers.length,
                  totalCount: totalCount,
                ),
                if (widget.store.security.hasAnyPermission(<String>{
                  AppPermission.customersLedgerView,
                  AppPermission.customersManage,
                }))
                  FilledButton.tonalIcon(
                    onPressed: _printingReceivables
                        ? null
                        : _printUnpaidCustomerAccounts,
                    icon: _printingReceivables
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator.adaptive(
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.print_outlined),
                    label: Text(_acceptedReceivablesReport
                        ? 'Reprint unpaid customer accounts'
                        : tr.text('print_unpaid_customer_accounts')),
                  ),
                FilledButton.icon(
                  onPressed: widget.store.security.canManageCustomers
                      ? () => _openCustomerForm(context)
                      : null,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: Text(tr.text('add_customer')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            decoration: InputDecoration(
                hintText: tr.text('search_customer'),
                prefixIcon: const Icon(Icons.search)),
            onChanged: (value) => setState(() {
              query = value;
              _resetCustomerReveal();
            }),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator.adaptive())
                : totalCount == 0
                    ? EmptyStateCard(
                        icon: Icons.people_outline,
                        title: tr.text('no_customers'),
                        subtitle: tr.text('no_customers_desc'))
                    : Card(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final rowExtent =
                                constraints.maxWidth < 620 ? 132.0 : 104.0;
                            return ListView.builder(
                              scrollCacheExtent:
                                  const ScrollCacheExtent.pixels(2000),
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              itemExtent: rowExtent,
                              itemCount:
                                  customers.length + (hasLoadMore ? 1 : 0),
                              itemBuilder: (context, index) {
                                if (index >= customers.length) {
                                  return Center(
                                    child: TextButton.icon(
                                      onPressed: onLoadMore,
                                      icon: const Icon(Icons.expand_more),
                                      label: Text(
                                        '${tr.text('more')} '
                                        '(${customers.length}/$totalCount)',
                                      ),
                                    ),
                                  );
                                }
                                final customer = customers[index];
                                return ListTile(
                                  leading: const CircleAvatar(
                                      child: Icon(Icons.person_outline)),
                                  title: Text(customer.name),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          '${customer.phone} ? ${customer.address}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis),
                                      const SizedBox(height: 4),
                                      Text(
                                        accountBalanceText(
                                            context,
                                            widget.store,
                                            'customer',
                                            customer.id),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: accountBalanceColor(
                                                context,
                                                widget.store,
                                                'customer',
                                                customer.id),
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ],
                                  ),
                                  trailing: VentioResponsive.isMobile(context)
                                      ? PopupMenuButton<String>(
                                          tooltip: tr.text('actions'),
                                          onSelected: (value) {
                                            if (value == 'ledger' &&
                                                widget.store.security.hasAnyPermission(<String>{
                                                  AppPermission
                                                      .customersLedgerView,
                                                  AppPermission.customersManage,
                                                })) {
                                              showAccountLedgerSheet(
                                                  context: context,
                                                  store: widget.store,
                                                  accountType: 'customer',
                                                  accountId: customer.id,
                                                  accountName: customer.name);
                                            }
                                            if (value == 'statement' &&
                                                widget.store.security.hasAnyPermission(<String>{
                                                  AppPermission
                                                      .customersLedgerView,
                                                  AppPermission.customersManage,
                                                })) {
                                              unawaited(
                                                printAccountStatementForAccount(
                                                  context: context,
                                                  store: widget.store,
                                                  accountType: 'customer',
                                                  accountId: customer.id,
                                                  accountName: customer.name,
                                                ),
                                              );
                                            }
                                            if (value == 'payment' &&
                                                widget.store.security.hasAnyPermission(<String>{
                                                  AppPermission
                                                      .customersPaymentManage,
                                                  AppPermission.customersManage,
                                                })) {
                                              unawaited(
                                                _openCustomerPayment(customer),
                                              );
                                            }
                                            if (value == 'edit' &&
                                                widget
                                                    .store.security.canManageCustomers) {
                                              _openCustomerForm(context,
                                                  customer: customer);
                                            }
                                            if (value == 'delete' &&
                                                widget
                                                    .store.security.canManageCustomers) {
                                              _deleteCustomer(
                                                  context, customer);
                                            }
                                          },
                                          itemBuilder: (context) => [
                                            PopupMenuItem(
                                                value: 'ledger',
                                                child: Text(
                                                    tr.text('account_ledger'))),
                                            PopupMenuItem(
                                                value: 'statement',
                                                child: Text(tr.text(
                                                    'print_account_statement'))),
                                            PopupMenuItem(
                                                value: 'payment',
                                                child: Text(tr
                                                    .text('receive_payment'))),
                                            PopupMenuItem(
                                                value: 'edit',
                                                child: Text(tr.text('edit'))),
                                            PopupMenuItem(
                                                value: 'delete',
                                                child: Text(tr.text('delete'))),
                                          ],
                                        )
                                      : Wrap(
                                          children: [
                                            IconButton(
                                                onPressed: widget.store.security.hasAnyPermission(<String>{
                                                  AppPermission
                                                      .customersLedgerView,
                                                  AppPermission.customersManage,
                                                })
                                                    ? () =>
                                                        showAccountLedgerSheet(
                                                            context: context,
                                                            store: widget.store,
                                                            accountType:
                                                                'customer',
                                                            accountId:
                                                                customer.id,
                                                            accountName:
                                                                customer.name)
                                                    : null,
                                                icon: const Icon(Icons
                                                    .receipt_long_outlined),
                                                tooltip:
                                                    tr.text('account_ledger')),
                                            IconButton(
                                                onPressed: widget.store.security.hasAnyPermission(<String>{
                                                  AppPermission
                                                      .customersLedgerView,
                                                  AppPermission.customersManage,
                                                })
                                                    ? () => unawaited(
                                                          printAccountStatementForAccount(
                                                            context: context,
                                                            store: widget.store,
                                                            accountType:
                                                                'customer',
                                                            accountId:
                                                                customer.id,
                                                            accountName:
                                                                customer.name,
                                                          ),
                                                        )
                                                    : null,
                                                icon: const Icon(
                                                    Icons.print_outlined),
                                                tooltip: tr.text(
                                                    'print_account_statement')),
                                            IconButton(
                                                onPressed: widget.store.security.hasAnyPermission(<String>{
                                                  AppPermission
                                                      .customersPaymentManage,
                                                  AppPermission.customersManage,
                                                })
                                                    ? () => unawaited(
                                                        _openCustomerPayment(
                                                            customer))
                                                    : null,
                                                icon: const Icon(
                                                    Icons.payments_outlined),
                                                tooltip:
                                                    tr.text('receive_payment')),
                                            IconButton(
                                                onPressed: widget.store.security.canManageCustomers
                                                    ? () => _openCustomerForm(
                                                        context,
                                                        customer: customer)
                                                    : null,
                                                icon: const Icon(
                                                    Icons.edit_outlined),
                                                tooltip: tr.text('edit')),
                                            IconButton(
                                                onPressed: widget.store.security.canManageCustomers
                                                    ? () => _deleteCustomer(
                                                        context, customer)
                                                    : null,
                                                icon: const Icon(
                                                    Icons.delete_outline),
                                                tooltip: tr.text('delete')),
                                          ],
                                        ),
                                );
                              },
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteCustomer(BuildContext context, Customer customer) async {
    if (!widget.store.security.canManageCustomers) return;
    final tr = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr.text('confirm_delete')),
        content: Text('${tr.text('delete_confirm_message')} ${customer.name}?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr.text('cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            child: Text(tr.text('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.store.commerce.deleteCustomer(customer.id);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr
              .text('customer_deleted')
              .replaceAll('{name}', customer.name))));
    }
  }

  Future<void> _openCustomerForm(BuildContext context,
      {Customer? customer}) async {
    if (!widget.store.security.canManageCustomers) return;
    final result = await showDialog<Customer>(
      context: context,
      builder: (_) => _CustomerDialog(customer: customer),
    );
    if (result != null) {
      await widget.store.commerce.addOrUpdateCustomer(result);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLocalizations.of(context).text(
                customer == null ? 'customer_saved' : 'customer_updated'))));
      }
    }
  }
}

class _CustomerQueryResult {
  const _CustomerQueryResult({
    required this.items,
    required this.totalCount,
  });

  final List<Customer> items;
  final int totalCount;

  bool get hasMore => items.length < totalCount;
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

class _CustomerDialog extends StatefulWidget {
  const _CustomerDialog({this.customer});

  final Customer? customer;

  @override
  State<_CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends State<_CustomerDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController nameController;
  late final TextEditingController phoneController;
  late final TextEditingController addressController;

  @override
  void initState() {
    super.initState();
    final customer = widget.customer;
    nameController = TextEditingController(text: customer?.name ?? '');
    phoneController = TextEditingController(text: customer?.phone ?? '');
    addressController = TextEditingController(text: customer?.address ?? '');
  }

  @override
  void dispose() {
    nameController.dispose();
    phoneController.dispose();
    addressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tr = AppLocalizations.of(context);
    final dialogWidth = VentioResponsive.modalMaxWidth(context, 600);
    return AlertDialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: VentioResponsive.pagePadding(context),
        vertical: 24,
      ),
      constraints: BoxConstraints(maxWidth: dialogWidth),
      title: Text(widget.customer == null
          ? tr.text('add_customer')
          : tr.text('edit_customer')),
      content: SizedBox(
        width: dialogWidth,
        child: ResponsiveDialogBox(
          maxWidth: dialogWidth,
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                    controller: nameController,
                    decoration:
                        InputDecoration(labelText: tr.text('customer_name')),
                    validator: _required),
                const SizedBox(height: 12),
                TextFormField(
                    controller: phoneController,
                    decoration: InputDecoration(labelText: tr.text('phone'))),
                const SizedBox(height: 12),
                TextFormField(
                    controller: addressController,
                    decoration: InputDecoration(labelText: tr.text('address'))),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr.text('cancel'))),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
              context,
              Customer(
                id: widget.customer?.id ??
                    DateTime.now().microsecondsSinceEpoch.toString(),
                name: nameController.text.trim(),
                phone: phoneController.text.trim(),
                address: addressController.text.trim(),
              ),
            );
          },
          child: Text(tr.text('save')),
        ),
      ],
    );
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;
}
