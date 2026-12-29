import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services/accounting_service.dart';
import '../../core/services/account_statement_pdf_service.dart';
import '../../core/services/print_service.dart';
import 'package:ventio/core/contracts/application_session.dart';
import '../../models/accounting_account.dart';
import '../../models/expense.dart';

final Set<String> _printingAccountStatementKeys = <String>{};
final Set<String> _printingExpenseStatementStoreIds = <String>{};
var _accountStatementIntentSequence = 0;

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
  final printKey =
      '${store.runtime.identity.storeId.trim().toLowerCase()}\u0000'
      '${accountType.trim().toLowerCase()}\u0000${accountId.trim()}';
  if (!_printingAccountStatementKeys.add(printKey)) return;
  try {
    final range = await pickAccountStatementDateRange(context);
    if (range == null || !context.mounted) return;
    await _dispatchAccountStatementIntent(
      context: context,
      requestId: _newAccountStatementRequestId(printKey),
      accountType: accountType,
      accountId: accountId,
      accountName: accountName,
      store: store,
      from: _startOfDay(range.start),
      to: _endOfDay(range.end),
      locale: Localizations.localeOf(context),
    );
  } catch (error) {
    if (!context.mounted) return;
    _showPrintError(context, error);
  } finally {
    _printingAccountStatementKeys.remove(printKey);
  }
}

String _newAccountStatementRequestId(String printKey) =>
    '$printKey:${DateTime.now().microsecondsSinceEpoch}:${++_accountStatementIntentSequence}';

Future<void> _dispatchAccountStatementIntent({
  required BuildContext context,
  required String requestId,
  required String accountType,
  required String accountId,
  required String accountName,
  required ApplicationSession store,
  required DateTime from,
  required DateTime to,
  required Locale locale,
}) async {
  if (!context.mounted) return;
  PrintDispatchOutcome outcome;
  try {
    outcome = await AccountStatementPdfService.printAccountStatement(
      context: context,
      requestId: requestId,
      accountType: accountType,
      accountName: accountName,
      transactions: store.accounting.transactionsForAccount(
        accountType,
        accountId,
      ),
      from: from,
      to: to,
      profile: store.runtime.profile,
      locale: locale,
    );
  } catch (error) {
    if (!context.mounted) return;
    final languageCode = Localizations.localeOf(context).languageCode;
    final message = languageCode == 'ar'
        ? 'لم يبدأ الإرسال. يمكنك إعادة المحاولة.'
        : languageCode == 'fr'
            ? 'L’envoi n’a pas commencé. Vous pouvez réessayer.'
            : 'The print did not start. You can retry.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('$message ($error)'),
      action: SnackBarAction(
        label: languageCode == 'ar'
            ? 'إعادة المحاولة'
            : languageCode == 'fr'
                ? 'Réessayer'
                : 'Retry',
        onPressed: () => unawaited(_dispatchAccountStatementIntent(
          context: context,
          requestId: requestId,
          accountType: accountType,
          accountId: accountId,
          accountName: accountName,
          store: store,
          from: from,
          to: to,
          locale: locale,
        )),
      ),
    ));
    return;
  }

  if (!context.mounted || outcome == PrintDispatchOutcome.accepted) return;
  final languageCode = Localizations.localeOf(context).languageCode;
  if (outcome == PrintDispatchOutcome.rejected) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(languageCode == 'ar'
          ? 'لم يقبل نظام الطباعة الطلب.'
          : languageCode == 'fr'
              ? 'Le système d’impression a refusé la demande.'
              : 'The print system did not accept the request.'),
      action: SnackBarAction(
        label: languageCode == 'ar'
            ? 'إعادة المحاولة'
            : languageCode == 'fr'
                ? 'Réessayer'
                : 'Retry',
        onPressed: () => unawaited(_dispatchAccountStatementIntent(
          context: context,
          requestId: requestId,
          accountType: accountType,
          accountId: accountId,
          accountName: accountName,
          store: store,
          from: from,
          to: to,
          locale: locale,
        )),
      ),
    ));
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(languageCode == 'ar'
          ? 'حالة الطباعة غير مؤكدة'
          : languageCode == 'fr'
              ? 'État d’impression incertain'
              : 'Print status is uncertain'),
      content: Text(languageCode == 'ar'
          ? 'قد يكون الكشف قد طُبع بالفعل. هل تريد بدء طباعة جديدة؟'
          : languageCode == 'fr'
              ? 'Le relevé a peut-être déjà été imprimé. Démarrer une nouvelle impression ?'
              : 'The statement may already have printed. Start a new print?'),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(languageCode == 'ar'
              ? 'إلغاء'
              : languageCode == 'fr'
                  ? 'Annuler'
                  : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(languageCode == 'ar'
              ? 'طباعة نسخة أخرى'
              : languageCode == 'fr'
                  ? 'Imprimer une autre copie'
                  : 'Print another copy'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  await _dispatchAccountStatementIntent(
    context: context,
    requestId: _newAccountStatementRequestId(
      '${store.runtime.identity.storeId}|$accountType|$accountId',
    ),
    accountType: accountType,
    accountId: accountId,
    accountName: accountName,
    store: store,
    from: from,
    to: to,
    locale: locale,
  );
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

    final accountIds = await _resolveExpenseAccountIds(store.commerce.expenses);
    if (!context.mounted) return;
    final selectedExpenses = selection.accountIds == null
        ? store.commerce.expenses
        : store.commerce.expenses
            .where((expense) =>
                selection.accountIds!.contains(accountIds[expense.id]))
            .toList(growable: false);
    await _dispatchExpenseStatementIntent(
      context: context,
      requestId: _newAccountStatementRequestId('expense:$storeId'),
      expenses: selectedExpenses,
      from: _startOfDay(range.start),
      to: _endOfDay(range.end),
      accountName: selection.label,
      store: store,
      locale: Localizations.localeOf(context),
    );
  } catch (error) {
    if (!context.mounted) return;
    _showPrintError(context, error);
  } finally {
    _printingExpenseStatementStoreIds.remove(storeId);
  }
}

Future<void> _dispatchExpenseStatementIntent({
  required BuildContext context,
  required String requestId,
  required List<Expense> expenses,
  required DateTime from,
  required DateTime to,
  required String accountName,
  required ApplicationSession store,
  required Locale locale,
}) async {
  if (!context.mounted) return;
  PrintDispatchOutcome outcome;
  try {
    outcome = await AccountStatementPdfService.printExpenseStatement(
      context: context,
      requestId: requestId,
      expenses: expenses,
      from: from,
      to: to,
      profile: store.runtime.profile,
      accountName: accountName,
      locale: locale,
    );
  } catch (error) {
    if (!context.mounted) return;
    final languageCode = Localizations.localeOf(context).languageCode;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(languageCode == 'ar'
          ? 'لم يبدأ الإرسال. يمكنك إعادة المحاولة. ($error)'
          : languageCode == 'fr'
              ? 'L’envoi n’a pas commencé. Vous pouvez réessayer. ($error)'
              : 'The print did not start. You can retry. ($error)'),
      action: SnackBarAction(
        label: languageCode == 'ar'
            ? 'إعادة المحاولة'
            : languageCode == 'fr'
                ? 'Réessayer'
                : 'Retry',
        onPressed: () => unawaited(_retryExpenseStatementIntent(
          context: context,
          requestId: requestId,
          expenses: expenses,
          from: from,
          to: to,
          accountName: accountName,
          store: store,
          locale: locale,
        )),
      ),
    ));
    return;
  }

  if (!context.mounted || outcome == PrintDispatchOutcome.accepted) return;
  final languageCode = Localizations.localeOf(context).languageCode;
  if (outcome == PrintDispatchOutcome.rejected) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(languageCode == 'ar'
          ? 'لم يقبل نظام الطباعة الطلب.'
          : languageCode == 'fr'
              ? 'Le système d’impression a refusé la demande.'
              : 'The print system did not accept the request.'),
      action: SnackBarAction(
        label: languageCode == 'ar'
            ? 'إعادة المحاولة'
            : languageCode == 'fr'
                ? 'Réessayer'
                : 'Retry',
        onPressed: () => unawaited(_retryExpenseStatementIntent(
          context: context,
          requestId: requestId,
          expenses: expenses,
          from: from,
          to: to,
          accountName: accountName,
          store: store,
          locale: locale,
        )),
      ),
    ));
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(languageCode == 'ar'
          ? 'حالة الطباعة غير مؤكدة'
          : languageCode == 'fr'
              ? 'État d’impression incertain'
              : 'Print status is uncertain'),
      content: Text(languageCode == 'ar'
          ? 'قد يكون الكشف قد طُبع بالفعل. هل تريد بدء طباعة جديدة؟'
          : languageCode == 'fr'
              ? 'Le relevé a peut-être déjà été imprimé. Démarrer une nouvelle impression ?'
              : 'The statement may already have printed. Start a new print?'),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(languageCode == 'ar'
              ? 'إلغاء'
              : languageCode == 'fr'
                  ? 'Annuler'
                  : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(languageCode == 'ar'
              ? 'طباعة نسخة أخرى'
              : languageCode == 'fr'
                  ? 'Imprimer une autre copie'
                  : 'Print another copy'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  await _dispatchExpenseStatementIntent(
    context: context,
    requestId: _newAccountStatementRequestId(
      'expense:${store.runtime.identity.storeId.trim().toLowerCase()}',
    ),
    expenses: expenses,
    from: from,
    to: to,
    accountName: accountName,
    store: store,
    locale: locale,
  );
}

Future<void> _retryExpenseStatementIntent({
  required BuildContext context,
  required String requestId,
  required List<Expense> expenses,
  required DateTime from,
  required DateTime to,
  required String accountName,
  required ApplicationSession store,
  required Locale locale,
}) async {
  final storeId = store.runtime.identity.storeId.trim().toLowerCase();
  if (!_printingExpenseStatementStoreIds.add(storeId)) return;
  try {
    await _dispatchExpenseStatementIntent(
      context: context,
      requestId: requestId,
      expenses: expenses,
      from: from,
      to: to,
      accountName: accountName,
      store: store,
      locale: locale,
    );
  } finally {
    _printingExpenseStatementStoreIds.remove(storeId);
  }
}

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
