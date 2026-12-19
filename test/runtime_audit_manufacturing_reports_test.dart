import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void _expectSourceContracts(String source, List<String> contracts) {
  for (final contract in contracts) {
    expect(source, contains(contract), reason: 'Missing source contract: $contract');
  }
}

void main() {
  test(
    "open manufacturing order edit is restricted to eligible orders and saves selected recipe inputs",
    () {
      final orderList =
          _source('lib/features/inventory/manufacturing_page_methods_01.dart');
      final editor =
          _source('lib/features/inventory/manufacturing_page_methods_03.dart');

      _expectSourceContracts(orderList, [
        "order.status.toLowerCase() == 'in_progress'",
        '_showEditOrderDialog(order)',
      ]);
      _expectSourceContracts(editor, [
        "if (<String>{'completed', 'complete', 'reversed', 'posted'}",
        'AppPermission.inventoryManufacturingManage',
        'updateManufacturingOrder(',
        'id: order.id,',
        'bomId: bomId,',
        'quantity: double.tryParse(qtyController.text.trim()) ?? 0,',
        'rawMaterialsWarehouseId: rawWarehouse.id,',
        'finishedGoodsWarehouseId: finishedWarehouse.id,',
        'notes: notesController.text,',
      ]);
    },
  );

  test(
    "bill of materials print estimates the selected recipe and sends it with profile and locale",
    () {
      final source =
          _source('lib/features/inventory/manufacturing_page_methods_01.dart');

      _expectSourceContracts(source, [
        'onPressed: () => _printBom(bom)',
        'Future<void> _printBom(BillOfMaterials bom)',
        'estimateBillOfMaterialsSnapshot(bom)',
        'ManufacturingPdfService.printBillOfMaterials(',
        'bom: estimatedBom,',
        'profile: widget.store.runtime.profile,',
        'locale: locale,',
      ]);
    },
  );

  test(
    "selected manufacturing orders print only visible selections with the chosen recipe detail option",
    () {
      final source =
          _source('lib/features/inventory/manufacturing_page_methods_01.dart');

      _expectSourceContracts(source, [
        'Future<void> _printSelectedOrders(',
        '_selectedOrderIds.contains(order.id)',
        'if (selectedOrders.isEmpty) return;',
        'includeDetails = value ?? false',
        'shouldPrint != true',
        'ManufacturingPdfService.printManufacturingOrders(',
        'orders: selectedOrders,',
        'bomsById: bomsById,',
        'includeDetails: includeDetails,',
      ]);
    },
  );

  test(
    "manufacturing order details show the saved order, warehouses, costs and matching recipe",
    () {
      final source =
          _source('lib/features/inventory/manufacturing_page_methods_02.dart');

      _expectSourceContracts(source, [
        'Future<void> _showOrderDetails(ManufacturingOrder order)',
        'candidate.id == order.bomId',
        "_orderDetailRow('رقم الأمر', 'Order number',",
        'order.outputProductName',
        'order.rawMaterialsWarehouseName',
        'order.finishedGoodsWarehouseName',
        'order.totalMaterialCost',
        'order.actualUnitCost',
        'if (bom != null)',
      ]);
    },
  );

  test(
    "recipe component addition keeps product and quantity rows aligned and persists the recipe",
    () {
      final source =
          _source('lib/features/inventory/manufacturing_page_methods_02.dart');

      _expectSourceContracts(source, [
        'AppPermission.inventoryManufacturingManage',
        'componentProductIds.add(null);',
        'componentQtyControllers.add(TextEditingController());',
        'Text(_t(\'add_component\'))',
        'components.add(BillOfMaterialsLine(',
        'createBillOfMaterials(',
        'updateBillOfMaterials(',
      ]);
    },
  );

  test(
    "recipe component removal preserves the final row and removes the matching quantity controller",
    () {
      final source =
          _source('lib/features/inventory/manufacturing_page_methods_02.dart');

      _expectSourceContracts(source, [
        'componentProductIds.length == 1',
        'componentProductIds.removeAt(index)',
        'componentQtyControllers.removeAt(index)',
        'components.add(BillOfMaterialsLine(',
        'updateBillOfMaterials(',
      ]);
    },
  );

  test(
    "operational report print maps each displayed summary metric to the report PDF",
    () {
      final source = _source('lib/features/reports/reports_page.dart');

      _expectSourceContracts(source, [
        'SimpleReportPdfService.printReport(',
        'documentKey: PrintDocumentKeys.report,',
        "title: tr.text('reports'),",
        'data.todaySales',
        'data.monthSales',
        'data.monthPurchases',
        'data.netProfit',
        'data.totalExpenses',
        'data.inventoryRetailValue',
        'data.lowStockCount',
        'data.todayCashIn',
        'data.todayCashOut',
      ]);
    },
  );

  test(
    "selected accounting report print captures the active page and routes it through configured PDF output",
    () {
      final source =
          _source('lib/features/accounting/accounting_page_report_navigation.dart');

      _expectSourceContracts(source, [
        'Future<void> _printCurrentPage() async',
        'RepaintBoundary(',
        'child: widget.child,',
        '_printBoundaryKey.currentContext?.findRenderObject()',
        'boundary.toImage(pixelRatio: captureRatio)',
        'PrintService.printPdf(',
        'documentKey: PrintDocumentKeys.accountingPage,',
        'selection.format == PrintPaperFormats.a4',
        "name: widget.title.trim().isEmpty ? 'accounting' : widget.title.trim()",
        'onPressed: _printing ? null : _printCurrentPage',
      ]);
    },
  );
}
