import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/expense.dart';
import '../../models/store_profile.dart';
import '../../models/print_settings.dart';
import 'local_database_service.dart';
import '../utils/currency_utils.dart';
import 'professional_pdf_theme.dart';
import 'print_intent_receipt_service.dart';
import 'print_service.dart';

final Set<String> _printingExpenseKeys = <String>{};
final Map<String, _PendingExpensePrintIntent> _pendingExpensePrintIntents =
    <String, _PendingExpensePrintIntent>{};

class ExpensePdfAmounts {
  const ExpensePdfAmounts({
    required this.originalAmount,
    required this.originalCurrency,
    required this.usdReferenceAmount,
    required this.formattedOriginalAmount,
    required this.formattedReferenceAmount,
  });

  final double originalAmount;
  final String originalCurrency;
  final double usdReferenceAmount;
  final String formattedOriginalAmount;
  final String formattedReferenceAmount;
}

class ExpensePdfService {
  static ExpensePdfAmounts calculateAmounts({
    required Expense expense,
    required StoreProfile profile,
  }) {
    final originalAmount = expense.originalAmount ?? expense.amount;
    return ExpensePdfAmounts(
      originalAmount: originalAmount,
      originalCurrency: expense.originalCurrency,
      usdReferenceAmount: expense.amount,
      formattedOriginalAmount: formatCurrency(
        originalAmount,
        currency: expense.originalCurrency,
        profile: profile,
      ),
      formattedReferenceAmount: formatUsdReferenceAmount(
        expense.amount,
        profile,
      ),
    );
  }

  static Future<Uint8List> buildExpensePdf({
    required Expense expense,
    required StoreProfile profile,
    Locale locale = const Locale('en'),
    PdfPageFormat pageFormat = PdfPageFormat.a4,
  }) async {
    final labels = _ExpensePdfLabels(locale.languageCode);
    final isArabic = labels.isArabic;
    final theme = await ProfessionalPdfTheme.loadTheme();
    final pdf = pw.Document(theme: theme);

    final amounts = calculateAmounts(expense: expense, profile: profile);
    final status = _statusLabel(labels, expense);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.fromLTRB(24, 22, 24, 22),
        textDirection: isArabic ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        header: (context) => context.pageNumber == 1
            ? ProfessionalPdfTheme.header(
                profile: profile,
                title: labels.expense,
                englishTitle: 'EXPENSE',
                isArabic: isArabic,
                meta: [
                  MapEntry(labels.no, expense.id),
                  MapEntry(labels.date, _formatDate(expense.date)),
                  MapEntry(labels.status, status),
                ],
              )
            : ProfessionalPdfTheme.compactHeader(
                profile: profile, title: labels.expense),
        footer: (context) => ProfessionalPdfTheme.footer(
            context: context, profile: profile, isArabic: isArabic),
        build: (_) => [
          ProfessionalPdfTheme.infoStrip(
            isArabic: isArabic,
            entries: [
              MapEntry(labels.title, expense.title),
              MapEntry(labels.category, expense.category),
              MapEntry(labels.status, status),
            ],
          ),
          pw.SizedBox(height: 14),
          ProfessionalPdfTheme.summaryBox(
            isArabic: isArabic,
            highlightIndex: 0,
            rows: [
              MapEntry(labels.amount, amounts.formattedOriginalAmount),
              MapEntry(labels.referenceAmount, amounts.formattedReferenceAmount),
            ],
          ),
          if (expense.notes.trim().isNotEmpty) ...[
            pw.SizedBox(height: 16),
            ProfessionalPdfTheme.note(labels.notes, expense.notes.trim(),
                isArabic: isArabic),
          ],
          if (expense.cancelReason.trim().isNotEmpty) ...[
            pw.SizedBox(height: 10),
            ProfessionalPdfTheme.note(
                labels.cancelReason, expense.cancelReason.trim(),
                isArabic: isArabic),
          ],
        ],
      ),
    );
    return pdf.save();
  }

  static Future<void> printExpense({
    BuildContext? context,
    required Expense expense,
    required StoreProfile profile,
    Locale locale = const Locale('en'),
    String? requestId,
    Map<String, String>? intentScope,
  }) async {
    final scope = intentScope ?? {
      'storeId': expense.storeId.trim(),
      'branchId': expense.branchId.trim(),
      'deviceId': expense.deviceId.trim(),
      'documentKey': PrintDocumentKeys.expense,
      'documentId': expense.id.trim(),
    };
    final printKey = _expensePrintKey(expense);
    if (!_printingExpenseKeys.add(printKey)) return;
    try {
      final hasExplicitRequest = requestId?.trim().isNotEmpty == true;
      final fingerprint = _expenseFingerprint(expense, profile, locale);
      var intentId = hasExplicitRequest
          ? requestId!.trim()
          : await PrintIntentReceiptService.requestId(
              scope: scope,
              fingerprint: fingerprint,
            );
      if (context != null && !context.mounted) return;
      if (!hasExplicitRequest && _hasAcceptedExpenseReceipt(expense, intentId)) {
        if (context == null ||
            !await _confirmExpenseReprint(context, alreadyAccepted: true) ||
            !context.mounted) {
          return;
        }
        intentId = await PrintIntentReceiptService.requestId(
          scope: scope,
          fingerprint: fingerprint,
          freshIntent: true,
        );
      }
      await _dispatchWithFeedback(
        context: context,
        intentScope: scope,
        requestId: intentId,
        expense: expense,
        profile: profile,
        locale: locale,
      );
    } finally {
      _printingExpenseKeys.remove(printKey);
    }
  }

  static Future<PrintDispatchOutcome> printExpenseWithIntent({
    BuildContext? context,
    required String requestId,
    required Expense expense,
    required StoreProfile profile,
    Locale locale = const Locale('en'),
  }) async {
    final cleanRequestId = requestId.trim();
    if (cleanRequestId.isEmpty) {
      throw ArgumentError.value(requestId, 'requestId', 'Must not be empty.');
    }
    final receiptKey = _expenseReceiptKey(expense, cleanRequestId);
    final fingerprint = _expenseFingerprint(expense, profile, locale);

    final pending = _pendingExpensePrintIntents[receiptKey];
    if (pending != null) {
      if (pending.fingerprint != fingerprint) {
        throw StateError(
          'Expense print request ID already used for different data.',
        );
      }
      return pending.result;
    }
    final persisted = LocalDatabaseService.getString(receiptKey);
    if (persisted != null) {
      Map<String, dynamic> decoded;
      try {
        decoded = jsonDecode(persisted) as Map<String, dynamic>;
      } catch (_) {
        return PrintDispatchOutcome.unknown;
      }
      if (decoded['version'] != 1) return PrintDispatchOutcome.unknown;
      if (decoded['fingerprint'] != fingerprint) {
        throw StateError(
          'Expense print request ID already used for different data.',
        );
      }
      switch (decoded['state']) {
        case 'accepted':
          return PrintDispatchOutcome.accepted;
        case 'dispatching':
        case 'unknown':
          return PrintDispatchOutcome.unknown;
        default:
          throw StateError('Expense print receipt has an invalid state.');
      }
    }

    final dispatch = _dispatchExpensePrintWithReceipt(
      context: context,
      receiptKey: receiptKey,
      fingerprint: fingerprint,
      expense: expense,
      profile: profile,
      locale: locale,
    );
    final intent = _PendingExpensePrintIntent(fingerprint, dispatch);
    _pendingExpensePrintIntents[receiptKey] = intent;
    try {
      return await dispatch;
    } finally {
      if (identical(_pendingExpensePrintIntents[receiptKey], intent)) {
        _pendingExpensePrintIntents.remove(receiptKey);
      }
    }
  }

  static String _expensePrintKey(Expense expense) =>
      '${expense.storeId.trim().toLowerCase()}\u0000${expense.id.trim()}';

  static String _expenseReceiptKey(Expense expense, String requestId) {
    final scope = jsonEncode([
      'expense_print',
      expense.storeId.trim().toLowerCase(),
      expense.branchId.trim().toLowerCase(),
      expense.deviceId.trim().toLowerCase(),
      expense.id.trim(),
      requestId,
    ]);
    return 'expense_print_intent_v1_${sha256.convert(utf8.encode(scope))}';
  }

  static String _expenseFingerprint(
    Expense expense, StoreProfile profile, Locale locale,
  ) =>
      PrintIntentReceiptService.fingerprintFor([
        expense.toJson(),
        profile.toJson(),
        locale.languageCode,
      ]);

  static bool _hasAcceptedExpenseReceipt(Expense expense, String requestId) {
    final raw = LocalDatabaseService.getString(_expenseReceiptKey(expense, requestId));
    if (raw == null) return false;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      return data['version'] == 1 && data['state'] == 'accepted';
    } catch (_) {
      return false;
    }
  }

  static Future<PrintDispatchOutcome> _dispatchExpensePrintWithReceipt({
    required BuildContext? context,
    required String receiptKey,
    required String fingerprint,
    required Expense expense,
    required StoreProfile profile,
    required Locale locale,
  }) async {
    await LocalDatabaseService.setString(
      receiptKey,
      jsonEncode(<String, Object>{
        'version': 1,
        'fingerprint': fingerprint,
        'state': 'dispatching',
      }),
    );
    var dispatchReturned = false;
    try {
      final outcome = await PrintService.printPdfWithOutcome(
        context: context,
        profile: profile,
        documentKey: PrintDocumentKeys.expense,
        bytesBuilder: (selection) => buildExpensePdf(
          expense: expense,
          profile: profile,
          locale: locale,
          pageFormat: PrintService.pageFormatFor(
            selection.format,
            fallback: PdfPageFormat.a4,
          ),
        ),
        name: expense.title,
        defaultFormat: PdfPageFormat.a4,
      );
      dispatchReturned = true;
      if (outcome == PrintDispatchOutcome.rejected) {
        await LocalDatabaseService.deleteString(receiptKey);
      } else {
        await LocalDatabaseService.setString(
          receiptKey,
          jsonEncode(<String, Object>{
            'version': 1,
            'fingerprint': fingerprint,
            'state': outcome == PrintDispatchOutcome.accepted
                ? 'accepted'
                : 'unknown',
          }),
        );
      }
      return outcome;
    } on PrintDispatchUnknown {
      try {
        await LocalDatabaseService.setString(
          receiptKey,
          jsonEncode(<String, Object>{
            'version': 1,
            'fingerprint': fingerprint,
            'state': 'unknown',
          }),
        );
      } catch (_) {
        // The pre-dispatch marker remains conservative if this write fails.
      }
      return PrintDispatchOutcome.unknown;
    } catch (_) {
      // Resolve failures and PDF-build failures occur before output dispatch.
      if (dispatchReturned) return PrintDispatchOutcome.unknown;
      await LocalDatabaseService.deleteString(receiptKey);
      rethrow;
    }
  }

  static Future<void> _dispatchWithFeedback({
    required BuildContext? context,
    required String requestId,
    required Map<String, String> intentScope,
    required Expense expense,
    required StoreProfile profile,
    required Locale locale,
  }) async {
    PrintDispatchOutcome outcome;
    try {
      outcome = await printExpenseWithIntent(
        context: context,
        requestId: requestId,
        expense: expense,
        profile: profile,
        locale: locale,
      );
    } catch (error) {
      if (context == null || !context.mounted) rethrow;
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
          onPressed: () => unawaited(_retryIntent(
            context: context,
            requestId: requestId,
            intentScope: intentScope,
            expense: expense,
            profile: profile,
            locale: locale,
          )),
        ),
      ));
      return;
    }

    if (outcome == PrintDispatchOutcome.accepted || context == null) return;
    if (!context.mounted) return;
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
          onPressed: () => unawaited(_retryIntent(
            context: context,
            requestId: requestId,
            intentScope: intentScope,
            expense: expense,
            profile: profile,
            locale: locale,
          )),
        ),
      ));
      return;
    }

    final confirmed = await _confirmExpenseReprint(context, alreadyAccepted: false);
    if (!confirmed || !context.mounted) return;
    final freshId = await PrintIntentReceiptService.requestId(
      scope: intentScope,
      fingerprint: _expenseFingerprint(expense, profile, locale),
      freshIntent: true,
    );
    if (!context.mounted) return;
    await _dispatchWithFeedback(
      context: context,
      requestId: freshId,
      intentScope: intentScope,
      expense: expense,
      profile: profile,
      locale: locale,
    );
  }

  static Future<bool> _confirmExpenseReprint(
    BuildContext context, {
    required bool alreadyAccepted,
  }) async {
    final languageCode = Localizations.localeOf(context).languageCode;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(alreadyAccepted
            ? (languageCode == 'ar'
                ? 'إعادة طباعة المصروف؟'
                : languageCode == 'fr'
                    ? 'Réimprimer la dépense ?'
                    : 'Reprint expense?')
            : languageCode == 'ar'
            ? 'حالة الطباعة غير مؤكدة'
            : languageCode == 'fr'
                ? 'État d’impression incertain'
                : 'Print status is uncertain'),
        content: Text(alreadyAccepted
            ? (languageCode == 'ar'
                ? 'قُبل طلب الطباعة السابق. هل تريد نسخة أخرى؟'
                : languageCode == 'fr'
                    ? 'La demande précédente a été acceptée. Imprimer une autre copie ?'
                    : 'The previous print request was accepted. Print another copy?')
            : languageCode == 'ar'
            ? 'قد يكون المصروف قد طُبع بالفعل. هل تريد بدء طباعة جديدة؟'
            : languageCode == 'fr'
                ? 'La dépense a peut-être déjà été imprimée. Démarrer une nouvelle impression ?'
                : 'The expense may already have printed. Start a new print?'),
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
    return confirmed == true;
  }

  static Future<void> _retryIntent({
    required BuildContext context,
    required String requestId,
    required Map<String, String> intentScope,
    required Expense expense,
    required StoreProfile profile,
    required Locale locale,
  }) async {
    final printKey = _expensePrintKey(expense);
    if (!_printingExpenseKeys.add(printKey)) return;
    try {
      await _dispatchWithFeedback(
        context: context,
        requestId: requestId,
        intentScope: intentScope,
        expense: expense,
        profile: profile,
        locale: locale,
      );
    } finally {
      _printingExpenseKeys.remove(printKey);
    }
  }

  static String _statusLabel(_ExpensePdfLabels labels, Expense expense) =>
      expense.isCancelled
          ? labels.cancelled
          : expense.isPosted
              ? labels.posted
              : labels.draft;

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
  }
}

class _PendingExpensePrintIntent {
  const _PendingExpensePrintIntent(this.fingerprint, this.result);

  final String fingerprint;
  final Future<PrintDispatchOutcome> result;
}

class _ExpensePdfLabels {
  const _ExpensePdfLabels(this.languageCode);

  final String languageCode;

  bool get isArabic => languageCode == 'ar';
  bool get isFrench => languageCode == 'fr';

  String get expense => isArabic
      ? 'المصروف'
      : isFrench
          ? 'Dépense'
          : 'Expense';
  String get phone => isArabic
      ? 'الهاتف'
      : isFrench
          ? 'Téléphone'
          : 'Phone';
  String get address => isArabic
      ? 'العنوان'
      : isFrench
          ? 'Adresse'
          : 'Address';
  String get no => isArabic
      ? 'الرقم'
      : isFrench
          ? 'N°'
          : 'No';
  String get date => isArabic
      ? 'التاريخ'
      : isFrench
          ? 'Date'
          : 'Date';
  String get status => isArabic
      ? 'الحالة'
      : isFrench
          ? 'Statut'
          : 'Status';
  String get field => isArabic
      ? 'الحقل'
      : isFrench
          ? 'Champ'
          : 'Field';
  String get value => isArabic
      ? 'القيمة'
      : isFrench
          ? 'Valeur'
          : 'Value';
  String get title => isArabic
      ? 'العنوان'
      : isFrench
          ? 'Titre'
          : 'Title';
  String get category => isArabic
      ? 'الفئة'
      : isFrench
          ? 'Catégorie'
          : 'Category';
  String get amount => isArabic
      ? 'المبلغ'
      : isFrench
          ? 'Montant'
          : 'Amount';
  String get referenceAmount => isArabic
      ? 'القيمة المرجعية'
      : isFrench
          ? 'Montant de référence'
          : 'Reference Amount';
  String get notes => isArabic
      ? 'ملاحظات'
      : isFrench
          ? 'Notes'
          : 'Notes';
  String get cancelReason => isArabic
      ? 'سبب الإلغاء'
      : isFrench
          ? 'Motif d’annulation'
          : 'Cancel Reason';
  String get draft => isArabic
      ? 'مسودة'
      : isFrench
          ? 'Brouillon'
          : 'Draft';
  String get posted => isArabic
      ? 'معتمد'
      : isFrench
          ? 'Comptabilisé'
          : 'Posted';
  String get cancelled => isArabic
      ? 'ملغي'
      : isFrench
          ? 'Annulé'
          : 'Cancelled';
}
