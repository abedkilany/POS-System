import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/services/accounting_service.dart';
import '../../core/services/account_statement_pdf_service.dart';
import '../../core/services/print_intent_receipt_service.dart';
import '../../core/services/print_service.dart';
import 'package:ventio/core/contracts/application_session.dart';
import '../../models/accounting_account.dart';
import '../../models/expense.dart';
import '../../models/print_settings.dart';

final Set<String> _printingAccountStatementKeys = <String>{};
final Set<String> _printingExpenseStatementStoreIds = <String>{};

Future<DateTimeRange?> pickAccountStatementDateRange(
  BuildContext context,
) async {
  final now = DateTime.now();
  final startOfMonth = DateTime(now.year, now.month, 1);
  final today = DateTime(now.year, now.month, now.day);
  return showDateRangePicker(
    context: context,
    firstDate: DateTime(2000),
    lastDate: DateTime(now.year + 10, 12, 31),
    currentDate: today,
    initialDateRange: DateTimeRange(start: startOfMonth, end: today),
    helpText: _dateRangeText(context, 'help'),
    saveText: _dateRangeText(context, 'save'),
  );
}

Future<void> printAccountStatementForAccount({
  required BuildContext context,
  required ApplicationSession store,
  required String accountType,
  required String accountId,
  required String accountName,
}) async {
  final busyKey = '${store.runtime.identity.storeId}|$accountType|$accountId';
  if (!_printingAccountStatementKeys.add(busyKey)) return;
  try {
    final range = await pickAccountStatementDateRange(context);
    if (range == null || !context.mounted) return;
    final from = _startOfDay(range.start);
    final to = _endOfDay(range.end);
    final transactions = store.accounting.transactionsForAccount(
      accountType,
      accountId,
    );
    final profile = store.runtime.profile;
    final locale = Localizations.localeOf(context);
    final scope = _statementScope(
      store,
      documentKey: PrintDocumentKeys.accountStatement,
      selection: [accountType, accountId],
      from: from,
      to: to,
    );
    await _dispatchStatement(
      context: context,
      scope: scope,
      fingerprint: AccountStatementPdfService.accountIntentFingerprint(
        accountType, accountName, transactions, from, to, profile, locale,
      ),
      activeRequests: _printingAccountStatementKeys,
      busyKey: busyKey,
      send: (requestId) => AccountStatementPdfService.printAccountStatement(
        context: context,
        requestId: requestId,
        accountType: accountType,
        accountName: accountName,
        transactions: transactions,
        from: from,
        to: to,
        profile: profile,
        locale: locale,
        intentScope: scope,
      ),
    );
  } catch (error) {
    if (context.mounted) _showPrintError(context, error);
  } finally {
    _printingAccountStatementKeys.remove(busyKey);
  }
}

Future<void> printExpenseStatementForPeriod({
  required BuildContext context,
  required ApplicationSession store,
}) async {
  final storeId = store.runtime.identity.storeId.trim().toLowerCase();
  if (!_printingExpenseStatementStoreIds.add(storeId)) return;
  try {
    final range = await pickAccountStatementDateRange(context);
    if (range == null || !context.mounted) return;
    final accounts = await AccountingService.listAccounts(activeOnly: true);
    if (!context.mounted) return;
    final selection = await _pickExpenseAccount(context, accounts);
    if (selection == null || !context.mounted) return;
    final from = _startOfDay(range.start);
    final to = _endOfDay(range.end);
    final allExpenses = store.commerce.expenses;
    final accountIds = await _resolveExpenseAccountIds(allExpenses);
    if (!context.mounted) return;
    final selectedExpenses = allExpenses.where((expense) =>
        selection.accountIds == null ||
        selection.accountIds!.contains(accountIds[expense.id])).toList();
    final profile = store.runtime.profile;
    final locale = Localizations.localeOf(context);
    final scope = _statementScope(
      store,
      documentKey: PrintDocumentKeys.expenseStatement,
      selection: selection.accountIds?.toList()?..sort(),
      from: from,
      to: to,
    );
    await _dispatchStatement(
      context: context,
      scope: scope,
      fingerprint: AccountStatementPdfService.expenseIntentFingerprint(
        selection.label, selectedExpenses, from, to, profile, locale,
      ),
      activeRequests: _printingExpenseStatementStoreIds,
      busyKey: storeId,
      send: (requestId) => AccountStatementPdfService.printExpenseStatement(
        context: context,
        requestId: requestId,
        expenses: selectedExpenses,
        from: from,
        to: to,
        profile: profile,
        accountName: selection.label,
        locale: locale,
        intentScope: scope,
      ),
    );
  } catch (error) {
    if (context.mounted) _showPrintError(context, error);
  } finally {
    _printingExpenseStatementStoreIds.remove(storeId);
  }
}

Map<String, String> _statementScope(
  ApplicationSession store, {
  required String documentKey,
  required List<String>? selection,
  required DateTime from,
  required DateTime to,
}) {
  final identity = store.runtime.identity;
  return {
    'storeId': identity.storeId.trim(),
    'branchId': identity.branchId.trim(),
    'deviceId': identity.deviceId.trim(),
    'actorId': store.security.activeUser?.id ?? '',
    'documentKey': documentKey,
    'selection': jsonEncode(selection),
    'from': from.toIso8601String(),
    'to': to.toIso8601String(),
  };
}

Future<void> _dispatchStatement({
  required BuildContext context,
  required Map<String, String> scope,
  required String fingerprint,
  required Set<String> activeRequests,
  required String busyKey,
  required Future<PrintDispatchOutcome> Function(String requestId) send,
  String? retryRequestId,
}) async {
  Future<void> retry(String sameRequestId) async {
    if (!context.mounted || !activeRequests.add(busyKey)) return;
    try {
      await _dispatchStatement(
        context: context,
        scope: scope,
        fingerprint: fingerprint,
        activeRequests: activeRequests,
        busyKey: busyKey,
        send: send,
        retryRequestId: sameRequestId,
      );
    } catch (error) {
      if (context.mounted) _showPrintError(context, error);
    } finally {
      activeRequests.remove(busyKey);
    }
  }

  var requestId = await PrintIntentReceiptService.requestId(
    scope: scope,
    fingerprint: fingerprint,
  );
  if (!context.mounted ||
      (retryRequestId != null && retryRequestId != requestId)) {
    return;
  }
  if (PrintIntentReceiptService.isAccepted(
    scope: scope,
    requestId: requestId,
    fingerprint: fingerprint,
  )) {
    if (!await _confirmStatementReprint(context, alreadyAccepted: true) ||
        !context.mounted) {
      return;
    }
    requestId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
      freshIntent: true,
    );
  }

  while (context.mounted) {
    PrintDispatchOutcome outcome;
    try {
      outcome = await send(requestId);
    } catch (error) {
      if (!context.mounted) return;
      _showStatementRetry(
        context,
        onRetry: () => retry(requestId),
        error: error,
      );
      return;
    }
    if (!context.mounted || outcome == PrintDispatchOutcome.accepted) return;
    if (outcome == PrintDispatchOutcome.rejected) {
      _showStatementRetry(context, onRetry: () => retry(requestId));
      return;
    }
    final confirmed = await _confirmStatementReprint(
      context,
      alreadyAccepted: false,
    );
    if (confirmed != true || !context.mounted) return;
    requestId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
      freshIntent: true,
    );
  }

}

void _showStatementRetry(
  BuildContext context, {
  required Future<void> Function() onRetry,
  Object? error,
}) {
  final language = Localizations.localeOf(context).languageCode;
  final message = error == null
      ? _statementMessage(language, 'لم يقبل نظام الطباعة الطلب.',
          'The print system did not accept the request.',
          'Le système d’impression a refusé la demande.')
      : '${_statementMessage(language, 'لم يبدأ الإرسال. يمكنك إعادة المحاولة.',
          'The print did not start. You can retry.',
          'L’envoi n’a pas commencé. Vous pouvez réessayer.')} ($error)';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(message),
    action: SnackBarAction(
      label: _statementMessage(language, 'إعادة المحاولة', 'Retry', 'Réessayer'),
      onPressed: () => unawaited(onRetry()),
    ),
  ));
}

Future<bool> _confirmStatementReprint(
  BuildContext context, {
  required bool alreadyAccepted,
}) async {
  final language = Localizations.localeOf(context).languageCode;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(alreadyAccepted
          ? _statementMessage(language, 'إعادة طباعة الكشف؟',
              'Reprint statement?', 'Réimprimer le relevé ?')
          : _statementMessage(language, 'حالة الطباعة غير مؤكدة',
              'Print status is uncertain', 'État d’impression incertain')),
      content: Text(alreadyAccepted
          ? _statementMessage(language, 'قُبل طلب الطباعة السابق. هل تريد نسخة أخرى؟',
              'The previous print request was accepted. Print another copy?',
              'La demande précédente a été acceptée. Imprimer une autre copie ?')
          : _statementMessage(language, 'قد يكون الكشف قد طُبع بالفعل. هل تريد بدء طباعة جديدة؟',
              'The statement may already have printed. Start a new print?',
              'Le relevé a peut-être déjà été imprimé. Démarrer une nouvelle impression ?')),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(_statementMessage(language, 'إلغاء', 'Cancel', 'Annuler')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(_statementMessage(language, 'طباعة نسخة أخرى',
              'Print another copy', 'Imprimer une autre copie')),
        ),
      ],
    ),
  );
  return confirmed == true;
}

String _statementMessage(String language, String ar, String en, String fr) =>
    switch (language) { 'ar' => ar, 'fr' => fr, _ => en };

Future<Map<String, String>> _resolveExpenseAccountIds(
  List<Expense> expenses,
) async {
  final roles = expenses
      .where((expense) => !expense.isDeleted)
      .map(AccountingService.expenseAccountRoleKeyForReport)
      .toSet();
  final result = <String, String>{};
  for (final role in roles) {
    try {
      result[role] = await AccountingService.resolveAccountRole(role);
    } catch (_) {
      // Keep the report usable if an old/custom expense has no role mapping.
    }
  }
  return <String, String>{
    for (final expense in expenses)
      expense.id:
          result[AccountingService.expenseAccountRoleKeyForReport(expense)] ??
              '',
  };
}

Future<_ExpenseAccountSelection?> _pickExpenseAccount(
  BuildContext context,
  List<AccountingAccount> accounts,
) async {
  final expenseAccounts = accounts
      .where((account) => account.type.trim().toLowerCase() == 'expense')
      .toList(growable: false);
  if (expenseAccounts.isEmpty) {
    return _ExpenseAccountSelection(
      accountIds: null,
      label: _allAccountsLabel(context),
    );
  }
  return showDialog<_ExpenseAccountSelection>(
    context: context,
    builder: (_) => _ExpenseAccountFilterDialog(accounts: expenseAccounts),
  );
}

String _allAccountsLabel(BuildContext context) {
  final languageCode = Localizations.localeOf(context).languageCode;
  if (languageCode == 'ar') return 'كل الحسابات';
  if (languageCode == 'fr') return 'Tous les comptes';
  return 'All accounts';
}

class _ExpenseAccountSelection {
  const _ExpenseAccountSelection(
      {required this.accountIds, required this.label});

  final Set<String>? accountIds;
  final String label;
}

class _ExpenseAccountFilterDialog extends StatefulWidget {
  const _ExpenseAccountFilterDialog({required this.accounts});

  final List<AccountingAccount> accounts;

  @override
  State<_ExpenseAccountFilterDialog> createState() =>
      _ExpenseAccountFilterDialogState();
}

class _ExpenseAccountFilterDialogState
    extends State<_ExpenseAccountFilterDialog> {
  String? selectedParentId;
  String? selectedAccountId;

  Map<String, List<AccountingAccount>> get _childrenByParent {
    final result = <String, List<AccountingAccount>>{};
    for (final account in widget.accounts) {
      if (account.parentId.trim().isNotEmpty) {
        (result[account.parentId] ??= <AccountingAccount>[]).add(account);
      }
    }
    for (final children in result.values) {
      children.sort((a, b) => a.code.compareTo(b.code));
    }
    return result;
  }

  List<AccountingAccount> get _roots {
    final ids = widget.accounts.map((account) => account.id).toSet();
    final roots = widget.accounts
        .where((account) =>
            account.parentId.trim().isEmpty ||
            !ids.contains(account.parentId.trim()))
        .toList(growable: false);
    return roots..sort((a, b) => a.code.compareTo(b.code));
  }

  List<AccountingAccount> _branch(String rootId) {
    final children = _childrenByParent;
    final result = <AccountingAccount>[];
    void visit(String parentId) {
      for (final child in children[parentId] ?? const <AccountingAccount>[]) {
        result.add(child);
        visit(child.id);
      }
    }

    final root = widget.accounts.where((account) => account.id == rootId);
    if (root.isNotEmpty) result.add(root.first);
    visit(rootId);
    return result;
  }

  String _text(String ar, String en, String fr) {
    final languageCode = Localizations.localeOf(context).languageCode;
    if (languageCode == 'ar') return ar;
    if (languageCode == 'fr') return fr;
    return en;
  }

  String _accountLabel(AccountingAccount account, {bool indent = false}) =>
      '${indent ? '   ' : ''}${account.code} - ${account.name}';

  @override
  Widget build(BuildContext context) {
    final branches = selectedParentId == null
        ? const <AccountingAccount>[]
        : _branch(selectedParentId!);
    final allLabel = _allAccountsLabel(context);
    final allChildrenLabel = _text(
      'كل الحسابات الفرعية',
      'All sub-accounts',
      'Tous les sous-comptes',
    );
    return AlertDialog(
      title: Text(_text('فلترة حساب المصاريف', 'Expense account filter',
          'Filtre du compte de dépenses')),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String?>(
              initialValue: selectedParentId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: _text(
                    'الحساب الأساسي', 'Primary account', 'Compte principal'),
              ),
              items: [
                DropdownMenuItem<String?>(value: null, child: Text(allLabel)),
                ..._roots.map((account) => DropdownMenuItem<String?>(
                      value: account.id,
                      child: Text(_accountLabel(account)),
                    )),
              ],
              onChanged: (value) => setState(() {
                selectedParentId = value;
                selectedAccountId = null;
              }),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String?>(
              initialValue: selectedAccountId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: _text('الحساب الفرعي', 'Sub-account', 'Sous-compte'),
              ),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(selectedParentId == null
                      ? _text(
                          'اختر الحساب الأساسي أولًا',
                          'Select a primary account first',
                          'Sélectionnez d’abord un compte principal')
                      : allChildrenLabel),
                ),
                ...branches.map((account) => DropdownMenuItem<String?>(
                      value: account.id,
                      child: Text(_accountLabel(account,
                          indent: account.id != selectedParentId)),
                    )),
              ],
              onChanged: selectedParentId == null
                  ? null
                  : (value) => setState(() => selectedAccountId = value),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_text('إلغاء', 'Cancel', 'Annuler')),
        ),
        FilledButton(
          onPressed: () {
            final ids = selectedParentId == null
                ? null
                : (selectedAccountId == null
                    ? _branch(selectedParentId!)
                        .map((account) => account.id)
                        .toSet()
                    : _branch(selectedAccountId!)
                        .map((account) => account.id)
                        .toSet());
            final selected = selectedAccountId == null
                ? (selectedParentId == null
                    ? allLabel
                    : _accountLabel(_roots.firstWhere(
                        (account) => account.id == selectedParentId)))
                : _accountLabel(branches
                    .firstWhere((account) => account.id == selectedAccountId));
            Navigator.pop(
              context,
              _ExpenseAccountSelection(accountIds: ids, label: selected),
            );
          },
          child: Text(_text('متابعة', 'Continue', 'Continuer')),
        ),
      ],
    );
  }
}

DateTime _startOfDay(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime _endOfDay(DateTime value) =>
    DateTime(value.year, value.month, value.day, 23, 59, 59, 999);

String _dateRangeText(BuildContext context, String key) {
  final languageCode = Localizations.localeOf(context).languageCode;
  if (languageCode == 'ar') {
    return key == 'save' ? 'تم' : 'حدد فترة الكشف';
  }
  if (languageCode == 'fr') {
    return key == 'save' ? 'Terminé' : 'Sélectionner la période';
  }
  return key == 'save' ? 'Done' : 'Select statement period';
}

void _showPrintError(BuildContext context, Object error) {
  final languageCode = Localizations.localeOf(context).languageCode;
  final prefix = languageCode == 'ar'
      ? 'تعذر طباعة كشف الحساب'
      : languageCode == 'fr'
          ? 'Impossible d’imprimer le relevé'
          : 'Could not print the statement';
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('$prefix: $error')),
  );
}
