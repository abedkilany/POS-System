import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_read_tool_service.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

// The package set has no PDF parser that decodes embedded-font CMaps. Keep
// semantic PDF artifact coverage explicitly NOT_RUN until an approved decoder
// can read the saved file and compare these values from its extracted text.
const _assistantPdfSemanticArtifactGate = 'NOT_RUN';
const _assistantPdfArtifactPath =
    'test/runtime_audit_t01c_next_assistant_reports_test.dart';
const _assistantPdfArtifactSelector =
    'FilePicker.saveFile bytes for the selected sales_summary and sales_invoice_details turn reports';
const _assistantPdfValuesNotDecoded =
    'invoice id, invoice total, quantities, currency, and report totals are not decoded from PDF bytes';

class _AssistantReportsPicker extends FilePicker {
  _AssistantReportsPicker(this.path);

  final String path;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    if (bytes != null) await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }
}

String _dateText(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'New Chat clears only the actor local draft without report permission',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 't01c-a06-aux045-no-grants',
          fullName: 'Assistant actor without grants',
          username: 't01c-a06-aux045-no-grants',
          passwordHash: '',
          roleId: 't01c-a06-aux045-no-grants',
        ),
        currentRole: 'Assistant actor without grants',
        permissions: const <String>{},
        rememberLogin: false,
      );

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      final question = find.byType(TextField);
      await tester.enterText(question, 'Transient local draft.');
      await tester.tap(find.byTooltip(tr.text('assistant_new_chat')));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(question).controller!.text, isEmpty);
      final counts = await fixture.database.customSelect('''
        SELECT
          (SELECT COUNT(*) FROM assistant_conversations) AS conversations,
          (SELECT COUNT(*) FROM assistant_chat_turns) AS turns
      ''').getSingle();
      expect(counts.read<int>('conversations'), 0);
      expect(counts.read<int>('turns'), 0);
    },
  );

  testWidgets('selected sale values reach PDF export; artifact text remains NOT_RUN',
      (tester) async {
    final output = File('${Directory.systemTemp.path}/t01c-a06-sales-summary.pdf');
    addTearDown(() async {
      if (await output.exists()) await output.delete();
    });
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 't01c-a06-assistant-sales-product',
        code: 'T01C-A06-REPORT',
        name: 'Selected report product',
        price: 12,
        cost: 5,
        stock: 8,
        category: 'A06 report fixture',
      ),
    );
    final createdSale = await fixture.store.commerce.createSale(
      customerName: 'A06 report fixture customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: 't01c-a06-assistant-sales-product',
          productName: 'Selected report product',
          quantity: 3,
          unitPrice: 12,
          unitCost: 5,
        ),
      ],
    );
    final today = DateTime.now();
    final report = await AssistantReadToolService.execute(
      store: fixture.store,
      name: 'sales_summary',
      arguments: <String, Object?>{
        'from': _dateText(today),
        'to': _dateText(today),
      },
      now: today,
    );
    final reportData = report['data'] as Map<String, Object?>;
    final totals = reportData['grossBaseAmountsByCurrency'] as List<dynamic>;
    expect(reportData['invoiceCount'], 1);
    expect((totals.single as Map<String, Object?>)['grossAmount'], 36);

    final sourceSale = fixture.store.commerce.sales.singleWhere(
      (candidate) => candidate.id == createdSale.id,
    );
    final invoiceDetailsReport = await AssistantReadToolService.execute(
      store: fixture.store,
      name: 'sales_invoice_details',
      arguments: <String, Object?>{'query': sourceSale.id},
      now: today,
    );
    final invoiceData = invoiceDetailsReport['data'] as Map<String, Object?>;
    final invoiceRows = invoiceData['invoices'] as List<dynamic>;
    final selectedInvoice = invoiceRows.single as Map<String, Object?>;
    expect(selectedInvoice['id'], sourceSale.id);
    expect(selectedInvoice['invoiceTotal'], sourceSale.invoiceTotal);
    expect(selectedInvoice['baseAmount'], sourceSale.effectiveBaseAmount);

    final history = AssistantChatHistoryStore();
    final pending = await history.beginExchange(
      fixture.store,
      userContent: 'Export the selected sales summary.',
    );
    await history.completeExchange(
      fixture.store,
      exchangeId: pending.exchangeId,
      assistantContent: 'Selected report total: 36 USD.',
      reports: <AssistantJsonMap>[report, invoiceDetailsReport],
    );
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 't01c-a06-assistant-exporter',
        fullName: 'A06 report exporter',
        username: 't01c-a06-assistant-exporter',
        passwordHash: '',
        roleId: 't01c-a06-assistant-exporter',
      ),
      currentRole: 'A06 report exporter',
      permissions: const <String>{
        AppPermission.salesView,
        AppPermission.reportsExport,
      },
      rememberLogin: false,
    );
    final previousPicker = FilePicker.platform;
    FilePicker.platform = _AssistantReportsPicker(output.path);
    addTearDown(() => FilePicker.platform = previousPicker);

    await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(AssistantChatPage)),
    );
    await tester.tap(find.text(tr.text('assistant_export_pdf')));
    await tester.pumpAndSettle();

    expect(await output.exists(), isTrue);
    expect(String.fromCharCodes((await output.readAsBytes()).take(5)), '%PDF-');
    expect(reportData['invoiceCount'], 1);
    expect(_assistantPdfSemanticArtifactGate, 'NOT_RUN');
    expect(_assistantPdfArtifactPath,
        'test/runtime_audit_t01c_next_assistant_reports_test.dart');
    expect(_assistantPdfArtifactSelector,
        contains('FilePicker.saveFile bytes'));
    expect(_assistantPdfValuesNotDecoded,
        contains('are not decoded from PDF bytes'));
  });
}
