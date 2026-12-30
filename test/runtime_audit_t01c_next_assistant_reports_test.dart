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

import 'helpers/runtime_audit_pdf_text.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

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
      final history = AssistantChatHistoryStore();
      final ownerExchange = await history.beginExchange(
        fixture.store,
        userContent: 'Read the owner-only accounting report.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: ownerExchange.exchangeId,
        assistantContent: 'Owner-only accounting fixture.',
        reports: <AssistantJsonMap>[
          {'name': 'owner-only report', 'data': {'total': 890}},
        ],
      );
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
      expect(fixture.store.security.canViewSales, isFalse);
      expect(
        fixture.store.security.hasPermission(AppPermission.reportsExport),
        isFalse,
      );
      final actorExchange = await history.beginExchange(
        fixture.store,
        userContent: 'Saved actor conversation.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: actorExchange.exchangeId,
        assistantContent: 'Actor history fixture.',
        reports: const <AssistantJsonMap>[],
      );

      Future<List<Object?>> savedChatRows() async => [
        (await fixture.database.customSelect(
          'SELECT * FROM assistant_conversations ORDER BY id',
        ).get()).map((row) => row.data).toList(),
        (await fixture.database.customSelect(
          'SELECT * FROM assistant_chat_turns ORDER BY id',
        ).get()).map((row) => row.data).toList(),
      ];

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      final question = find.byType(TextField);
      final savedRows = await savedChatRows();
      expect(find.text('Actor history fixture.'), findsOneWidget);
      expect(find.text('Owner-only accounting fixture.'), findsNothing);
      expect(find.text(tr.text('assistant_export_pdf')), findsNothing);
      await tester.enterText(question, 'Transient local draft.');
      await tester.tap(find.byTooltip(tr.text('assistant_new_chat')));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(question).controller!.text, isEmpty);
      expect(find.text('Actor history fixture.'), findsNothing);
      expect(find.text('Owner-only accounting fixture.'), findsNothing);
      expect(find.text(tr.text('assistant_export_pdf')), findsNothing);
      expect(await savedChatRows(), savedRows);
    },
  );

  testWidgets('AUX-051 selected sale values reach decoded assistant PDF export',
      (tester) async {
    final output = File('${Directory.systemTemp.path}/t01c-a06-sales-summary.pdf');
    addTearDown(() async {
      if (await output.exists()) await output.delete();
    });
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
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
    final unrelatedSale = await fixture.store.commerce.createSale(
      customerName: 'Out of range report customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: 't01c-a06-assistant-sales-product',
          productName: 'Excluded old report product',
          quantity: 1,
          unitPrice: 900,
          unitCost: 500,
        ),
      ],
    );
    await fixture.database.customStatement(
      'UPDATE sales SET document_date = ? WHERE id = ?',
      <Object?>[
        _dateText(today.subtract(const Duration(days: 3))),
        unrelatedSale.id,
      ],
    );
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
    final selectedItems = selectedInvoice['items'] as List<dynamic>;
    final selectedItem = selectedItems.single as Map<String, Object?>;
    expect(
      invoiceRows.whereType<Map<String, Object?>>().map((row) => row['id']),
      isNot(contains(unrelatedSale.id)),
    );
    expect(selectedInvoice['id'], sourceSale.id);
    expect(selectedInvoice['invoiceTotal'], sourceSale.invoiceTotal);
    expect(selectedInvoice['baseAmount'], sourceSale.effectiveBaseAmount);
    expect(selectedItem['productId'], 't01c-a06-assistant-sales-product');
    expect(selectedItem['quantity'], 3);
    expect(selectedItem['unitPrice'], 12);
    expect(selectedItem['lineTotal'], 36);
    expect(selectedItem['unitPriceCurrency'], sourceSale.baseCurrency);
    expect(selectedItem['lineTotalCurrency'], sourceSale.baseCurrency);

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
    final exportedBytes = await output.readAsBytes();
    expect(String.fromCharCodes(exportedBytes.take(5)), '%PDF-');
    final exportedText = decodeRuntimeAuditPdfText(exportedBytes)
        .replaceAll(RegExp(r'\s+'), ' ');
    expect(exportedText, contains(sourceSale.id));
    expect(exportedText, isNot(contains(unrelatedSale.id)));
    expect(exportedText, isNot(contains('Excluded old report product')));
    expect(exportedText,
        contains('invoiceTotal ${sourceSale.invoiceTotal}'));
    expect(exportedText,
        contains('baseAmount ${sourceSale.effectiveBaseAmount}'));
    expect(exportedText, contains('Selected report product'));
    expect(
      RegExp(r'"productId"\s*:\s*"t01c-a06-assistant-sales-product"')
          .hasMatch(exportedText),
      isTrue,
      reason: 'decoded invoice items retain the exact selected product id',
    );
    expect(
      RegExp(r'"quantity"\s*:\s*3(?:\.0)?').hasMatch(exportedText),
      isTrue,
      reason: 'invoice items are JSON-encoded in the exported value cell',
    );
    expect(
      RegExp(r'"unitPrice"\s*:\s*12(?:\.0)?').hasMatch(exportedText),
      isTrue,
    );
    expect(
      RegExp(r'"lineTotal"\s*:\s*36(?:\.0)?').hasMatch(exportedText),
      isTrue,
    );
    expect(
      RegExp(r'"unitPriceCurrency"\s*:\s*"USD"').hasMatch(exportedText),
      isTrue,
    );
    expect(
      RegExp(r'"lineTotalCurrency"\s*:\s*"USD"').hasMatch(exportedText),
      isTrue,
    );
    expect(exportedText, contains('grossAmount 36'));
    expect(exportedText, contains('USD'));
    expect(reportData['invoiceCount'], 1);
  });
}
