import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_read_tool_service.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sale_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _M03AssistantPdfCalculationPicker extends FilePicker {
  _M03AssistantPdfCalculationPicker(this.path);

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
    return path;
  }
}

String _dateText(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('assistant PDF export uses the calculated sales summary',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp('m03-pdf-calc-');
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    final output = File('${directory.path}/calculated-sales-report.pdf');
    final fixture = await m03OpenWidgetFixture(tester);
    m03UseWideView(tester);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-pdf-calculation-product',
        code: 'M03-PDF-CALC',
        name: 'PDF calculation item',
        price: 12,
        cost: 5,
        stock: 8,
        category: 'M03 PDF calculation',
      ),
    );
    await fixture.store.commerce.createSale(
      customerName: 'M03 PDF calculation customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: 'm03-w1-pdf-calculation-product',
          productName: 'PDF calculation item',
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
    final data = report['data'] as Map<String, Object?>;
    final currencyTotals = data['grossBaseAmountsByCurrency'] as List<dynamic>;
    final usdTotals = currencyTotals.single as Map<String, Object?>;
    expect(data['invoiceCount'], 1);
    expect(usdTotals['currency'], 'USD');
    expect(usdTotals['grossAmount'], 36);

    final history = AssistantChatHistoryStore();
    final pending = await history.beginExchange(
      fixture.store,
      userContent: 'Export the calculated sales summary.',
    );
    await history.completeExchange(
      fixture.store,
      exchangeId: pending.exchangeId,
      assistantContent: 'Gross sales total 36 USD across one invoice.',
      reports: <AssistantJsonMap>[report],
    );
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w1-pdf-calculation-exporter',
        fullName: 'M03 PDF calculation exporter',
        username: 'm03-pdf-calculation-exporter',
        passwordHash: '',
        roleId: 'm03-pdf-calculation-exporter',
      ),
      currentRole: 'm03-pdf-calculation-exporter',
      permissions: const <String>{AppPermission.reportsExport},
      rememberLogin: false,
    );
    final previousPicker = FilePicker.platform;
    FilePicker.platform = _M03AssistantPdfCalculationPicker(output.path);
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
  });
}
