import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/services/cash_ledger_service.dart';
import '../../core/services/cash_receipt_pdf_service.dart';
import '../../core/services/payment_voucher_service.dart';
import '../../core/services/print_intent_receipt_service.dart';
import '../../core/services/print_service.dart';
import '../../core/services/cash_reversal_service.dart';
import '../../core/storage/sqlite/sqlite_migration_manager.dart';
import '../../core/utils/currency_utils.dart';
import 'package:ventio/core/contracts/application_session.dart';
import '../../models/cash_ledger_transaction.dart';

class CashHistoryPanel extends StatefulWidget {
  const CashHistoryPanel({
    super.key,
    required this.store,
    required this.cashLocationId,
    required this.currentSessionId,
    required this.refreshKey,
  });

  final ApplicationSession store;
  final String cashLocationId;
  final String currentSessionId;
  final int refreshKey;

  @override
  State<CashHistoryPanel> createState() => _CashHistoryPanelState();
}

class _CashHistoryPanelState extends State<CashHistoryPanel> {
  static const int _loadBatchSize = 500;
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  String _direction = '';
  String _type = '';
  bool _showAllReceipts = false;
  final Set<String> _printingReceiptIds = <String>{};
  late Future<_CashHistorySnapshot> _future;

  CashLedgerService get _ledger => CashLedgerService.current();

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant CashHistoryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshKey != widget.refreshKey ||
        oldWidget.cashLocationId != widget.cashLocationId ||
        oldWidget.currentSessionId != widget.currentSessionId) {
      _reload();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  String _l(AppLocalizations tr, String en, String ar) => tr.isArabic ? ar : en;

  final Set<String> _acceptedReceiptIds = <String>{};

  Future<bool> _confirmAmbiguousReceiptRetry(
    BuildContext dialogContext,
    AppLocalizations tr,
  ) async {
    final retry = await showDialog<bool>(
      context: dialogContext,
      builder: (context) => AlertDialog(
        title: Text(_l(tr, 'Print status unknown', 'حالة الطباعة غير معروفة')),
        content: Text(_l(
          tr,
          'The printer may have accepted this receipt. Check the printer before printing again to avoid a duplicate.',
          'قد تكون الطابعة قد قبلت هذا الإيصال. تحقق من الطابعة قبل إعادة الطباعة لتجنب نسخة مكررة.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_l(tr, 'Keep receipt', 'إبقاء الإيصال')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_l(tr, 'Print again', 'إعادة الطباعة')),
          ),
        ],
      ),
    );
    return retry ?? false;
  }

  Future<bool> _confirmKnownReceiptReprint(
    BuildContext dialogContext,
    AppLocalizations tr,
  ) async {
    final reprint = await showDialog<bool>(
      context: dialogContext,
      builder: (context) => AlertDialog(
        title: Text(_l(tr, 'Reprint receipt?', 'إعادة طباعة الإيصال؟')),
        content: Text(_l(
          tr,
          'This receipt was already accepted by the print service. Reprinting will send it again.',
          'سبق أن قبلت خدمة الطباعة هذا الإيصال. ستؤدي إعادة الطباعة إلى إرساله مرة أخرى.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_l(tr, 'Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_l(tr, 'Reprint', 'إعادة الطباعة')),
          ),
        ],
      ),
    );
    return reprint ?? false;
  }

  Future<_CashHistorySnapshot> _load() async {
    if (widget.cashLocationId.trim().isEmpty) {
      return const _CashHistorySnapshot(
        rows: <CashLedgerTransaction>[],
        total: 0,
        summary: CashLedgerSummary(movementCount: 0, cashIn: 0, cashOut: 0),
      );
    }
    final database = SqliteMigrationManager.database;
    if (database != null) {
      // Phase 4 reads only Cash Ledger. Older vouchers can exist without a
      // matching ledger row, so materialize their immutable history first.
      // This never changes the stored cash balance and is idempotent.
      await PaymentVoucherService(database).backfillLegacyCashLedger();
    }
    final sessionId = widget.currentSessionId.trim();
    if (sessionId.isEmpty && !_showAllReceipts) {
      return const _CashHistorySnapshot(
        rows: <CashLedgerTransaction>[],
        total: 0,
        summary: CashLedgerSummary(movementCount: 0, cashIn: 0, cashOut: 0),
      );
    }
    // By default history is locked to the open shift. The historical mode
    // removes only the session filter and keeps the cash-location filter
    // authoritative. It must not force type='receipt': legacy and older
    // cash-in records can use receipt-compatible types such as cash_in or
    // sale_payment and should remain discoverable in the historical view.
    DateTime? from;
    DateTime? to;
    final args = (
      cashLocationId: widget.cashLocationId,
      cashDrawerSessionId: _showAllReceipts ? '' : sessionId,
      direction: _direction,
      type: _type,
      search: _searchController.text.trim(),
      from: from,
      to: to,
    );
    final rows = <CashLedgerTransaction>[];
    var offset = 0;
    while (true) {
      final batch = await _ledger.list(
        cashLocationId: args.cashLocationId,
        cashDrawerSessionId: args.cashDrawerSessionId,
        direction: args.direction,
        type: args.type,
        search: args.search,
        from: args.from,
        to: args.to,
        limit: _loadBatchSize,
        offset: offset,
      );
      rows.addAll(batch);
      if (batch.length < _loadBatchSize) break;
      offset += batch.length;
    }
    final countFuture = _ledger.count(
      cashLocationId: args.cashLocationId,
      cashDrawerSessionId: args.cashDrawerSessionId,
      direction: args.direction,
      type: args.type,
      search: args.search,
      from: args.from,
      to: args.to,
    );
    final summaryFuture = _ledger.summary(
      cashLocationId: args.cashLocationId,
      cashDrawerSessionId: args.cashDrawerSessionId,
      direction: args.direction,
      type: args.type,
      search: args.search,
      from: args.from,
      to: args.to,
    );
    final total = await countFuture;
    final summary = await summaryFuture;
    return _CashHistorySnapshot(rows: rows, total: total, summary: summary);
  }

  void _reload() {
    if (!mounted) return;
    setState(() => _future = _load());
  }

  void _changeFilter(VoidCallback change) {
    setState(() {
      change();
      _future = _load();
    });
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      _changeFilter(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final tr = AppLocalizations.of(context);
    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                const Icon(Icons.history_rounded),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _l(tr, 'Cash history', 'سجل حركة الصندوق'),
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  tooltip: _l(tr, 'Refresh', 'تحديث'),
                  onPressed: _reload,
                  icon: const Icon(Icons.refresh_rounded),
                ),
                const SizedBox(width: 4),
                FilledButton.tonalIcon(
                  onPressed: () {
                    setState(() {
                      _showAllReceipts = !_showAllReceipts;
                      _direction = '';
                      _type = '';
                      _future = _load();
                    });
                  },
                  icon: Icon(_showAllReceipts
                      ? Icons.history_rounded
                      : Icons.receipt_long_outlined),
                  label: Text(_showAllReceipts
                      ? _l(tr, 'Current shift', 'الوردية الحالية')
                      : _l(tr, 'All old cash movements',
                          'كل الحركات النقدية القديمة')),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 270,
                  child: TextField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: _l(tr, 'Invoice, party, user, note…',
                          'فاتورة، طرف، مستخدم، ملاحظة…'),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () {
                                _searchController.clear();
                                _changeFilter(() {});
                              },
                              icon: const Icon(Icons.close_rounded),
                            ),
                    ),
                  ),
                ),
                DropdownButton<String>(
                  value: _direction,
                  onChanged: (value) =>
                      _changeFilter(() => _direction = value ?? ''),
                  items: [
                    DropdownMenuItem(
                        value: '',
                        child: Text(_l(tr, 'All directions', 'كل الاتجاهات'))),
                    DropdownMenuItem(
                        value: 'in', child: Text(_l(tr, 'Cash in', 'داخل'))),
                    DropdownMenuItem(
                        value: 'out', child: Text(_l(tr, 'Cash out', 'خارج'))),
                  ],
                ),
                DropdownButton<String>(
                  value: _type,
                  onChanged: (value) =>
                      _changeFilter(() => _type = value ?? ''),
                  items: [
                    DropdownMenuItem(
                        value: '',
                        child: Text(_l(tr, 'All types', 'كل الأنواع'))),
                    DropdownMenuItem(
                        value: 'receipt',
                        child: Text(_l(tr, 'Receipt', 'قبض'))),
                    DropdownMenuItem(
                        value: 'supplier_payment',
                        child: Text(_l(tr, 'Supplier payment', 'دفع مورد'))),
                    DropdownMenuItem(
                        value: 'cash_deposit',
                        child: Text(_l(tr, 'Cash deposit', 'إيداع نقدي'))),
                    DropdownMenuItem(
                        value: 'cash_withdrawal',
                        child: Text(_l(tr, 'Cash withdrawal', 'سحب نقدي'))),
                    DropdownMenuItem(
                        value: 'expense',
                        child: Text(_l(tr, 'Expense', 'مصروف'))),
                    DropdownMenuItem(
                        value: 'vault_transfer',
                        child: Text(_l(tr, 'Vault transfer', 'تحويل خزنة'))),
                    DropdownMenuItem(
                        value: 'shift_transfer',
                        child: Text(_l(tr, 'Shift transfer', 'تحويل شيفت'))),
                    DropdownMenuItem(
                        value: 'refund',
                        child: Text(_l(tr, 'Refund', 'استرداد'))),
                    DropdownMenuItem(
                        value: 'supplier_refund',
                        child:
                            Text(_l(tr, 'Supplier refund', 'استرداد من مورد'))),
                    DropdownMenuItem(
                        value: 'expense_refund',
                        child: Text(
                            _l(tr, 'Expense refund', 'استرداد زائد مصروف'))),
                    DropdownMenuItem(
                        value: 'shortage',
                        child: Text(_l(tr, 'Cash shortage', 'عجز نقدي'))),
                    DropdownMenuItem(
                        value: 'overage',
                        child: Text(_l(tr, 'Cash overage', 'زيادة نقدية'))),
                    DropdownMenuItem(
                        value: 'reversal',
                        child: Text(_l(tr, 'Reversal', 'عكس حركة'))),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: FutureBuilder<_CashHistorySnapshot>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                          localizeRuntimeMessage(snapshot.error.toString(), tr),
                          textAlign: TextAlign.center),
                    ),
                  );
                }
                final data = snapshot.data ??
                    const _CashHistorySnapshot(
                      rows: <CashLedgerTransaction>[],
                      total: 0,
                      summary: CashLedgerSummary(
                          movementCount: 0, cashIn: 0, cashOut: 0),
                    );
                return Column(
                  children: [
                    _summaryBar(context, tr, data.summary),
                    const Divider(height: 1),
                    Expanded(
                      child: data.rows.isEmpty
                          ? Center(
                              child: Text(_l(tr, 'No cash movements found.',
                                  'لا توجد حركات صندوق مطابقة.')))
                          : ListView.separated(
                              itemCount: data.rows.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) =>
                                  _movementTile(context, tr, data.rows[index]),
                            ),
                    ),
                    const Divider(height: 1),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryBar(
      BuildContext context, AppLocalizations tr, CashLedgerSummary value) {
    String money(double amount) =>
        formatUsdReferenceAmount(amount, widget.store.runtime.profile);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Wrap(
        spacing: 22,
        runSpacing: 8,
        children: [
          _summaryItem(context, _l(tr, 'Movements', 'الحركات'),
              '${value.movementCount}', Icons.receipt_long_outlined),
          _summaryItem(context, _l(tr, 'In', 'داخل'), money(value.cashIn),
              Icons.south_west_rounded),
          _summaryItem(context, _l(tr, 'Out', 'خارج'), money(value.cashOut),
              Icons.north_east_rounded),
          _summaryItem(context, _l(tr, 'Net', 'الصافي'), money(value.net),
              Icons.account_balance_wallet_outlined),
        ],
      ),
    );
  }

  Widget _summaryItem(
      BuildContext context, String label, String value, IconData icon) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 6),
        Text('$label: ', style: Theme.of(context).textTheme.bodySmall),
        Text(value,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(fontWeight: FontWeight.w800)),
      ],
    );
  }

  Widget _movementTile(
      BuildContext context, AppLocalizations tr, CashLedgerTransaction item) {
    final incoming = item.direction == 'in';
    final reference = item.referenceNumber.trim().isNotEmpty
        ? item.referenceNumber
        : item.referenceId;
    final subtitleParts = <String>[
      DateFormat('yyyy-MM-dd HH:mm:ss').format(item.occurredAt.toLocal()),
      if (reference.trim().isNotEmpty) reference,
      if (item.partyName.trim().isNotEmpty) item.partyName,
      if (item.createdBy.trim().isNotEmpty) item.createdBy,
    ];
    return ListTile(
      onTap: () => _showDetails(item),
      leading: CircleAvatar(
        child: Icon(
            incoming ? Icons.south_west_rounded : Icons.north_east_rounded),
      ),
      title: Text(_typeLabel(tr, item.type),
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitleParts.join(' • '),
          maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: Text(
        '${incoming ? '+' : '-'}${formatUsdReferenceAmount(item.amount, widget.store.runtime.profile)}',
        style: Theme.of(context)
            .textTheme
            .titleSmall
            ?.copyWith(fontWeight: FontWeight.w900),
      ),
    );
  }

  Future<void> _showDetails(CashLedgerTransaction item) async {
    final tr = AppLocalizations.of(context);
    final future = _ledger.detailsFor(item);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_l(tr, 'Cash movement details', 'تفاصيل حركة الصندوق')),
        content: SizedBox(
          width: 560,
          child: FutureBuilder<CashLedgerDetails>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                    height: 180,
                    child: Center(child: CircularProgressIndicator()));
              }
              final details = snapshot.data;
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _detailRow(
                        tr, _l(tr, 'Transaction ID', 'رقم الحركة'), item.id),
                    _detailRow(
                        tr, _l(tr, 'Type', 'النوع'), _typeLabel(tr, item.type)),
                    _detailRow(
                        tr,
                        _l(tr, 'Direction', 'الاتجاه'),
                        item.direction == 'in'
                            ? _l(tr, 'In', 'داخل')
                            : _l(tr, 'Out', 'خارج')),
                    _detailRow(tr, _l(tr, 'Amount', 'المبلغ'),
                        '${item.amount.toStringAsFixed(2)} ${item.currency}'),
                    _detailRow(
                        tr,
                        _l(tr, 'Occurred at', 'وقت الحركة'),
                        DateFormat('yyyy-MM-dd HH:mm:ss')
                            .format(item.occurredAt.toLocal())),
                    _detailRow(
                        tr,
                        _l(tr, 'Cash drawer', 'الصندوق'),
                        details == null
                            ? item.cashLocationId
                            : '${details.cashLocationName}${details.cashLocationCode.isEmpty ? '' : ' (${details.cashLocationCode})'}'),
                    _detailRow(
                        tr,
                        _l(tr, 'Shift', 'الوردية'),
                        details?.sessionNumber.isNotEmpty == true
                            ? '${details!.sessionNumber} • ${details.sessionStatus}'
                            : item.cashDrawerSessionId),
                    _detailRow(tr, _l(tr, 'Party', 'الطرف'), item.partyName),
                    _detailRow(
                        tr,
                        _l(tr, 'Reference', 'المرجع'),
                        [
                          item.referenceType,
                          item.referenceNumber,
                          item.referenceId
                        ].where((e) => e.trim().isNotEmpty).join(' • ')),
                    _detailRow(tr, _l(tr, 'Payment method', 'وسيلة الدفع'),
                        item.paymentMethod),
                    _detailRow(tr, _l(tr, 'User', 'المستخدم'), item.createdBy),
                    _detailRow(tr, _l(tr, 'Device', 'الجهاز'), item.deviceId),
                    _detailRow(tr, _l(tr, 'Branch', 'الفرع'), item.branchId),
                    _detailRow(tr, _l(tr, 'Notes', 'الملاحظات'), item.notes),
                    if (details?.allocationReferences.isNotEmpty == true)
                      _detailRow(
                        tr,
                        _l(tr, 'Allocated invoices', 'الفواتير المخصصة'),
                        details!.allocationReferences
                            .map((allocation) =>
                                '${allocation.referenceNumber.isNotEmpty ? allocation.referenceNumber : allocation.referenceId} • ${allocation.amount.toStringAsFixed(2)} ${allocation.currency}')
                            .join('\n'),
                      ),
                    _detailRow(
                        tr,
                        _l(tr, 'Journal entry', 'القيد المحاسبي'),
                        details?.journalEntryNo.isNotEmpty == true
                            ? '${details!.journalEntryNo} • ${details.journalStatus}'
                            : _l(tr, 'Not linked', 'غير مرتبط')),
                    if (details?.journalDescription.isNotEmpty == true)
                      _detailRow(tr, _l(tr, 'Journal description', 'وصف القيد'),
                          details!.journalDescription),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          StatefulBuilder(
            builder: (buttonContext, setPrintActionState) =>
              TextButton.icon(
                onPressed: () async {
                  if (!_printingReceiptIds.add(item.id)) return;
                  try {
                    final identity = widget.store.runtime.identity;
                    final profile = widget.store.runtime.profile;
                    final locale = Localizations.localeOf(context);
                    final scope = <String, String>{
                      'storeId': identity.storeId.trim(),
                      'branchId': identity.branchId.trim(),
                      'deviceId': identity.deviceId.trim(),
                      'actorId': widget.store.security.activeUser?.id ?? '',
                      'documentKey': 'cash_receipt',
                      'documentId': item.id,
                    };
                    final fingerprint = CashReceiptPdfService.intentFingerprint(
                      item,
                      profile,
                      locale,
                    );
                    var requestId = await PrintIntentReceiptService.requestId(
                      scope: scope,
                      fingerprint: fingerprint,
                    );
                    if (!dialogContext.mounted) return;
                    if (PrintIntentReceiptService.isAccepted(
                      scope: scope,
                      requestId: requestId,
                      fingerprint: fingerprint,
                    )) {
                      final reprint = await _confirmKnownReceiptReprint(
                        dialogContext,
                        tr,
                      );
                      if (!reprint || !dialogContext.mounted) return;
                      requestId = await PrintIntentReceiptService.requestId(
                        scope: scope,
                        fingerprint: fingerprint,
                        freshIntent: true,
                      );
                    }
                    Future<PrintDispatchOutcome> printReceipt(String intentId) =>
                        CashReceiptPdfService.printReceipt(
                          context: dialogContext,
                          transaction: item,
                          profile: profile,
                          locale: Localizations.localeOf(dialogContext),
                          intentScope: scope,
                          requestId: intentId,
                        );
                    if (!dialogContext.mounted) return;
                    var outcome = await printReceipt(requestId);
                    if (outcome == PrintDispatchOutcome.unknown &&
                        dialogContext.mounted) {
                      final retry = await _confirmAmbiguousReceiptRetry(
                        dialogContext,
                        tr,
                      );
                      if (retry && dialogContext.mounted) {
                        final freshId = await PrintIntentReceiptService.requestId(
                          scope: scope,
                          fingerprint: fingerprint,
                          freshIntent: true,
                        );
                        if (!dialogContext.mounted) return;
                        outcome = await printReceipt(freshId);
                        if (outcome == PrintDispatchOutcome.unknown &&
                            dialogContext.mounted) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(_l(
                                tr,
                                'Print outcome is still unknown. Check the printer before another reprint.',
                                'لا تزال نتيجة الطباعة غير معروفة. تحقق من الطابعة قبل إعادة الطباعة مرة أخرى.',
                              )),
                            ),
                          );
                        }
                      }
                    }
                    if (outcome == PrintDispatchOutcome.accepted &&
                        buttonContext.mounted) {
                      setPrintActionState(() => _acceptedReceiptIds.add(item.id));
                    }
                    if (outcome == PrintDispatchOutcome.rejected &&
                        dialogContext.mounted) {
                      ScaffoldMessenger.of(dialogContext).showSnackBar(
                        SnackBar(content: Text(tr.text('print_failed_before_dispatch'))),
                      );
                    }
                  } catch (error) {
                    if (!dialogContext.mounted) return;
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      SnackBar(
                          content:
                              Text(localizeRuntimeMessage(error.toString(), tr))),
                    );
                  } finally {
                    _printingReceiptIds.remove(item.id);
                  }
                },
                icon: const Icon(Icons.print_outlined),
                label: Text(_acceptedReceiptIds.contains(item.id)
                    ? _l(tr, 'Reprint receipt', 'إعادة طباعة الإيصال')
                    : _l(tr, 'Print receipt', 'طباعة الإيصال')),
              ),
          ),
          if (widget.store.security.canManageAccounting &&
              item.reversalOfId.isEmpty &&
              item.type != 'reversal' &&
              (<String>{
                    'cash_deposit',
                    'cash_withdrawal',
                    'cash_transfer',
                    'receipt_voucher',
                    'payment_voucher',
                    'sale_refund',
                    'purchase_refund',
                  }.contains(item.referenceType) ||
                  (item.referenceType == 'expense' &&
                      item.referenceId.startsWith('cashop'))))
            TextButton.icon(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: dialogContext,
                  builder: (confirmContext) => AlertDialog(
                    title: Text(
                        _l(tr, 'Reverse cash movement', 'عكس حركة الصندوق')),
                    content: Text(_l(
                      tr,
                      'The original movement will remain in history and an opposite reversal will be posted.',
                      'ستبقى الحركة الأصلية في السجل وسيتم إنشاء حركة عكس مقابلة لها.',
                    )),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(confirmContext, false),
                        child: Text(_l(tr, 'Cancel', 'إلغاء')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(confirmContext, true),
                        child: Text(_l(tr, 'Reverse', 'عكس')),
                      ),
                    ],
                  ),
                );
                if (confirmed != true) return;
                try {
                  final reversed =
                      await CashReversalService.current().reverseReference(
                    referenceType: item.referenceType,
                    referenceId: item.referenceId,
                    reason: 'Cash history reversal',
                    createdBy:
                        widget.store.security.currentUser?.fullName.trim().isNotEmpty ==
                                true
                            ? widget.store.security.currentUser!.fullName.trim()
                            : (widget.store.security.currentUser?.username ??
                                widget.store.security.currentRole),
                    createdByUserId: widget.store.security.currentUser?.id ?? '',
                    deviceId: widget.store.runtime.identity.deviceId,
                  );
                  if (reversed <= 0) {
                    throw StateError(_l(
                      tr,
                      'The cash movement was not reversed.',
                      'لم يتم عكس حركة الصندوق.',
                    ));
                  }
                  await widget.store.accounting.refreshFromSqlite();
                  if (!dialogContext.mounted) return;
                  Navigator.pop(dialogContext);
                  _reload();
                } catch (error) {
                  if (!dialogContext.mounted) return;
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(
                        content:
                            Text(localizeRuntimeMessage(error.toString(), tr))),
                  );
                }
              },
              icon: const Icon(Icons.undo_rounded),
              label: Text(_l(tr, 'Reverse', 'عكس')),
            ),
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_l(tr, 'Close', 'إغلاق'))),
        ],
      ),
    );
  }

  Widget _detailRow(AppLocalizations tr, String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 150,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
          const SizedBox(width: 10),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
  }

  String _typeLabel(AppLocalizations tr, String value) {
    switch (value) {
      case 'receipt':
        return _l(tr, 'Customer receipt', 'قبض من عميل');
      case 'supplier_payment':
        return _l(tr, 'Supplier payment', 'دفع لمورد');
      case 'sale_payment':
        return _l(tr, 'Sale payment', 'دفع بيع');
      case 'purchase_payment':
        return _l(tr, 'Purchase payment', 'دفع شراء');
      case 'expense':
        return _l(tr, 'Expense', 'مصروف');
      case 'cash_in':
        return _l(tr, 'Cash in', 'إدخال نقدي');
      case 'cash_out':
        return _l(tr, 'Cash out', 'إخراج نقدي');
      case 'cash_deposit':
        return _l(tr, 'Cash deposit', 'إيداع نقدي');
      case 'cash_withdrawal':
        return _l(tr, 'Cash withdrawal', 'سحب نقدي');
      case 'vault_transfer':
        return _l(tr, 'Vault transfer', 'تحويل خزنة');
      case 'shift_transfer':
        return _l(tr, 'Shift transfer', 'تحويل شيفت');
      case 'refund':
        return _l(tr, 'Refund', 'استرداد');
      case 'supplier_refund':
        return _l(tr, 'Supplier refund', 'استرداد من مورد');
      case 'expense_refund':
        return _l(tr, 'Expense refund', 'استرداد زائد مصروف');
      case 'shortage':
        return _l(tr, 'Cash shortage', 'عجز نقدي');
      case 'overage':
        return _l(tr, 'Cash overage', 'زيادة نقدية');
      case 'reversal':
        return _l(tr, 'Reversal', 'عكس حركة');
      case 'closing':
        return _l(tr, 'Closing', 'إغلاق');
      case 'opening':
        return _l(tr, 'Opening', 'افتتاح');
      default:
        return value.trim().isEmpty
            ? _l(tr, 'Cash movement', 'حركة نقدية')
            : value;
    }
  }
}

class _CashHistorySnapshot {
  const _CashHistorySnapshot(
      {required this.rows, required this.total, required this.summary});
  final List<CashLedgerTransaction> rows;
  final int total;
  final CashLedgerSummary summary;
}
