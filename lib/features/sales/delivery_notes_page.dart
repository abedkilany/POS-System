import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/localization/app_localizations.dart';
import '../../core/services/local_database_service.dart';
import 'package:ventio/core/contracts/application_session.dart';
import '../../models/delivery_note.dart';
import '../../models/sale.dart';
import '../../models/user_role.dart';
import '../../models/print_settings.dart';
import '../../core/services/pdf_font_loader.dart';
import '../../core/services/print_service.dart';

class DeliveryNotesPage extends StatefulWidget {
  const DeliveryNotesPage({super.key, required this.store});
  final ApplicationSession store;

  @override
  State<DeliveryNotesPage> createState() => _DeliveryNotesPageState();
}

class _DeliveryNotesPageState extends State<DeliveryNotesPage> {
  final Set<String> _printingNoteIds = <String>{};
  void _handleStoreChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_handleStoreChanged);
    widget.store.commerce.ensureDeliveryNotesLoaded();
  }

  @override
  void didUpdateWidget(covariant DeliveryNotesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_handleStoreChanged);
      widget.store.addListener(_handleStoreChanged);
      widget.store.commerce.ensureDeliveryNotesLoaded();
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_handleStoreChanged);
    super.dispose();
  }

  String _statusLabel(AppLocalizations tr, String status) {
    switch (status.toLowerCase()) {
      case 'delivered':
        return tr.text('delivered');
      case 'pending':
        return tr.text('connection_state_pending');
      case 'cancelled':
      case 'canceled':
        return tr.text('cancelled');
      default:
        return status;
    }
  }

  String _itemsCountLabel(AppLocalizations tr, int count) =>
      '$count ${tr.text('items')}';

  Future<void> _createFromSale() async {
    final tr = AppLocalizations.of(context);
    final eligibleSales =
        await LocalDatabaseService.queryEligibleDeliveryNoteSalesFromSqlite(
              limit: 100,
            ) ??
            widget.store.commerce.sales
                .where(
                  (item) =>
                      !item.isCancelled &&
                      widget.store.commerce.deliveryNoteForSale(item.id) == null,
                )
                .take(100)
                .toList(growable: false);
    if (!mounted) return;
    final sale = await showDialog<Sale>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(tr.text('create_delivery_note')),
          content: SizedBox(
            width: 480,
            child: eligibleSales.isEmpty
                ? Text(tr.text('no_eligible_delivery'))
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: eligibleSales.length,
                    itemBuilder: (context, index) {
                      final sale = eligibleSales[index];
                      return ListTile(
                        title: Text(sale.invoiceNo),
                        subtitle: Text(
                            '${sale.customerName} • ${_itemsCountLabel(tr, sale.items.length)}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).pop(sale),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(tr.text('close')))
          ],
        );
      },
    );
    if (sale == null) {
      return;
    }
    try {
      await widget.store.commerce.createDeliveryNoteFromSale(sale.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr.text('delivery_note_created'))));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _markDelivered(DeliveryNote note) async {
    final tr = AppLocalizations.of(context);
    await widget.store.commerce.markDeliveryNoteDelivered(note.id);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr.text('delivery_note_delivered'))));
    }
  }

  Future<void> _delete(DeliveryNote note) async {
    final tr = AppLocalizations.of(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr.text('delete_delivery_note')),
        content: Text(tr.format(
            'delete_delivery_note_question', {'deliveryNo': note.deliveryNo})),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr.text('cancel'))),
          FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr.text('delete'))),
        ],
      ),
    );
    if (confirm == true) await widget.store.commerce.deleteDeliveryNote(note.id);
  }

  Future<void> _printNote(DeliveryNote note) async {
    if (!mounted || _printingNoteIds.contains(note.id)) return;
    setState(() => _printingNoteIds.add(note.id));
    try {
      final tr = AppLocalizations.of(context);
      final profile = widget.store.runtime.profile;
      final title = '${tr.text('delivery_note')} ${note.deliveryNo}';
      final lines = <String>[
        '${tr.text('customer')}: ${note.customerName}',
        '${tr.text('invoice')}: ${note.invoiceNo}',
        '${tr.text('status')}: ${_statusLabel(tr, note.status)}',
        ...note.items.map((item) =>
            '${item.productName} • ${item.quantity} ${item.unitName}'.trim()),
      ];
      final fingerprint = jsonEncode(<String, Object>{
        'note': note.toJson(),
        'title': title,
        'lines': lines,
        'language': tr.locale.languageCode,
      });
      final stableRequestId = 'delivery-note:${note.id}:v${note.version}';
      var requestId = stableRequestId;
      final prior = await PrintIntentReceipts.lookup(
        profile: profile,
        documentKey: PrintDocumentKeys.deliveryNote,
        requestId: requestId,
        intentFingerprint: fingerprint,
      );
      if (prior != null) {
        final acceptedBefore = prior == PrintDispatchOutcome.accepted;
        final fresh = await _confirmFreshDeliveryNotePrint(
          acceptedBefore: acceptedBefore,
        );
        if (!fresh) return;
        requestId = '$stableRequestId:reprint:${DateTime.now().microsecondsSinceEpoch}';
      }

      while (mounted) {
        PrintDispatchOutcome outcome;
        try {
          final fonts = await PdfFontLoader.loadArabicFonts();
          if (!mounted) return;
          outcome = await PrintService.printPdfWithOutcome(
            context: context,
            profile: profile,
            documentKey: PrintDocumentKeys.deliveryNote,
            requestId: requestId,
            intentFingerprint: fingerprint,
            name: title,
            defaultFormat: PdfPageFormat.a4,
            bytesBuilder: (selection) async {
              final pdf = pw.Document(
                theme: pw.ThemeData.withFont(
                  base: fonts.regular,
                  bold: fonts.bold,
                ),
              );
              pdf.addPage(pw.MultiPage(
                pageFormat: PrintService.pageFormatFor(
                  selection.format,
                  fallback: PdfPageFormat.a4,
                ),
                textDirection: tr.locale.languageCode == 'ar'
                    ? pw.TextDirection.rtl
                    : pw.TextDirection.ltr,
                build: (_) => [
                  pw.Text(title,
                      style: pw.TextStyle(font: fonts.bold, fontSize: 20)),
                  pw.SizedBox(height: 16),
                  ...lines.map((line) => pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 8),
                        child: pw.Text(line),
                      )),
                ],
              ));
              return Uint8List.fromList(await pdf.save());
            },
          );
        } on PrintDispatchUnknown {
          final fresh = await _confirmFreshDeliveryNotePrint(
            acceptedBefore: false,
          );
          if (!fresh) return;
          requestId = '$stableRequestId:reprint:${DateTime.now().microsecondsSinceEpoch}';
          continue;
        } catch (_) {
          final retry = await _confirmDeliveryNoteRetry();
          if (!retry) return;
          continue;
        }
        if (outcome == PrintDispatchOutcome.accepted) return;
        if (outcome == PrintDispatchOutcome.unknown) {
          final fresh = await _confirmFreshDeliveryNotePrint(
            acceptedBefore: false,
          );
          if (!fresh) return;
          requestId = '$stableRequestId:reprint:${DateTime.now().microsecondsSinceEpoch}';
          continue;
        }
        if (outcome == PrintDispatchOutcome.rejected) {
          if (!await _confirmDeliveryNoteRetry()) return;
        }
      }
    } finally {
      if (mounted) {
        setState(() => _printingNoteIds.remove(note.id));
      } else {
        _printingNoteIds.remove(note.id);
      }
    }
  }

  Future<bool> _confirmFreshDeliveryNotePrint({
    required bool acceptedBefore,
  }) async {
    if (!mounted) return false;
    final tr = AppLocalizations.of(context);
    final uncertain = !acceptedBefore;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(uncertain
                ? (tr.locale.languageCode == 'ar'
                    ? 'نتيجة الطباعة غير مؤكدة'
                    : 'Print result is uncertain')
                : (tr.locale.languageCode == 'ar'
                    ? 'طُلبت الطباعة سابقًا'
                    : 'This print was already accepted')),
            content: Text(uncertain
                ? (tr.locale.languageCode == 'ar'
                    ? 'قد يكون الجهاز استلم المستند. تحقق قبل بدء طباعة جديدة.'
                    : 'The printer may have received this document. Check it before starting a fresh print.')
                : (tr.locale.languageCode == 'ar'
                    ? 'ابدأ طلب طباعة جديدًا لهذا المستند؟'
                    : 'Start a fresh print request for this document?')),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(tr.text('cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(tr.text('print')),
              ),
            ],
          ),
        ) ==
        true;
  }

  Future<bool> _confirmDeliveryNoteRetry() async {
    if (!mounted) return false;
    final tr = AppLocalizations.of(context);
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(tr.locale.languageCode == 'ar'
                ? 'تعذر بدء الطباعة'
                : 'Print did not start'),
            content: Text(tr.locale.languageCode == 'ar'
                ? 'يمكن إعادة المحاولة بنفس طلب الطباعة.'
                : 'You can retry the same print request.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(tr.text('cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(tr.text('print')),
              ),
            ],
          ),
        ) ==
        true;
  }

  @override
  Widget build(BuildContext context) {
    final tr = AppLocalizations.of(context);
    final canCreate = widget.store.security.hasAnyPermission(<String>{
      AppPermission.deliveryNotesManage,
      AppPermission.salesCreate,
    });
    final canDelete = widget.store.security.hasAnyPermission(<String>{
      AppPermission.deliveryNotesManage,
      AppPermission.salesCancel,
    });
    final canAccess = canCreate || canDelete;
    if (!canAccess) {
      return _AccessDeniedScaffold(
        title: tr.text('delivery_notes'),
        message: tr.text('no_access_current_role'),
      );
    }
    final notes = widget.store.commerce.deliveryNotes;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr.text('delivery_notes')),
        actions: [
          if (canCreate)
            IconButton(
              onPressed: _createFromSale,
              icon: const Icon(Icons.add),
              tooltip: tr.text('create_delivery_note'),
            )
        ],
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              onPressed: _createFromSale,
              icon: const Icon(Icons.local_shipping_outlined),
              label: Text(tr.text('create_delivery_note')),
            )
          : null,
      body: notes.isEmpty
          ? Center(child: Text(tr.text('no_delivery_notes')))
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: notes.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final note = notes[index];
                return Card(
                  child: ExpansionTile(
                    leading: CircleAvatar(
                        child: Icon(note.isDelivered
                            ? Icons.check
                            : Icons.local_shipping_outlined)),
                    title: Text(note.deliveryNo),
                    subtitle: Text(
                        '${note.customerName} • ${note.invoiceNo} • ${_statusLabel(tr, note.status)}'),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                            '${tr.text('date')}: ${note.date.toLocal().toString().split('.').first}'),
                      ),
                      const SizedBox(height: 8),
                      for (final item in note.items)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(item.productName),
                          trailing:
                              Text('${item.quantity} ${item.unitName}'.trim()),
                        ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton.icon(
                            onPressed: _printingNoteIds.contains(note.id)
                                ? null
                                : () => _printNote(note),
                            icon: const Icon(Icons.print_outlined),
                            label: Text(tr.text('print')),
                          ),
                          if (canCreate)
                            TextButton.icon(
                              onPressed: note.isDelivered
                                  ? null
                                  : () => _markDelivered(note),
                              icon: const Icon(Icons.done_all),
                              label: Text(tr.text('delivered')),
                            ),
                          if (canCreate && canDelete) const SizedBox(width: 8),
                          if (canDelete)
                            TextButton.icon(
                              onPressed: () => _delete(note),
                              icon: const Icon(Icons.delete_outline),
                              label: Text(tr.text('delete')),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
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
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 42),
                  const SizedBox(height: 12),
                  Text(
                    AppLocalizations.of(context).text('no_access_to_section'),
                    textAlign: TextAlign.center,
                  ),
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
