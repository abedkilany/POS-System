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
    "cash shift report prints the selected session with its ledger movements and detail mode",
    () {
      final source = _source('lib/features/cash/cash_page_methods_04.dart');

      _expectSourceContracts(source, [
        '_loadAllShiftMovements',
        'CashShiftReportPdfService',
        'session: session,',
        'movements: movements,',
        'detailed: printDetailed,',
        'profile: widget.store.runtime.profile,',
        'locale: Localizations.localeOf(',
      ]);
    },
  );

  test(
    "cash transaction receipt sends the selected ledger row and store presentation to PDF",
    () {
      final source = _source('lib/features/cash/cash_history_panel.dart');

      _expectSourceContracts(source, [
        'CashReceiptPdfService.printReceipt(',
        'transaction: item,',
        'profile: widget.store.runtime.profile,',
        'locale: Localizations.localeOf(context),',
        "_l(tr, 'Print receipt', 'طباعة الإيصال')",
      ]);
    },
  );

  test(
    "manual stock adjustment edit passes its version, delta, category, notes, evidence and batch allocations",
    () {
      final source = _source('lib/features/inventory/inventory_page_split_04.dart');

      _expectSourceContracts(source, [
        'manualStockAdjustmentVersion(operationId)',
        'editStockAdjustment(',
        'operationReferenceId: operationId,',
        'expectedVersion: expectedVersion,',
        'quantityDelta: nextDelta,',
        'adjustmentCategory: category,',
        'evidenceRef: evidenceController.text,',
        'batchAllocations: allocations,',
      ]);
    },
  );

  test(
    "counted line reset requires confirmation and targets the active session and selected product",
    () {
      final source = _source('lib/features/inventory/inventory_page_split_06.dart');

      _expectSourceContracts(source, [
        'shouldReset != true',
        'activeInventoryCountSession?.id',
        'resetInventoryCountLine(',
        'sessionId: activeSessionId,',
        'productId: product.id,',
      ]);
    },
  );

  test(
    "stock count cancellation calls the inventory workflow and refreshes after success",
    () {
      final source = _source('lib/features/inventory/inventory_page_split_05.dart');

      _expectSourceContracts(source, [
        'onPressed: () => _cancelCount(active.id)',
        'Future<void> _cancelCount(String id) async',
        'widget.store.inventory.cancelInventoryCount(id)',
        'if (mounted) setState(() {});',
      ]);
    },
  );

  test(
    "transfer order edit reloads saved lines and submits the expected version",
    () {
      final source = _source('lib/features/inventory/warehouse_transfer_page.dart');

      _expectSourceContracts(source, [
        'Future<void> _beginEditOrder(WarehouseTransferOrder order)',
        '_editingOrder = order,',
        'for (final item in order.items)',
        'widget.store.inventory.editWarehouseTransferOrder(',
        'orderId: editing.id,',
        'expectedVersion: editing.version,',
        'items: requestItems,',
      ]);
    },
  );

  test(
    "transfer history loads recent orders and opens the selected order details",
    () {
      final source = _source('lib/features/inventory/warehouse_transfer_page.dart');

      _expectSourceContracts(source, [
        'recentTransferOrders()',
        'onTap: () => _showOrderDetails(order)',
        '_showOrderDetails(order)',
        'order.fromWarehouseName',
        'order.toWarehouseName',
        'order.items.length',
      ]);
    },
  );

  test(
    "batch trace uses the required store and batch identity with a bounded depth",
    () {
      final source = _source('lib/core/services/inventory_traceability_service.dart');

      _expectSourceContracts(source, [
        'Future<Map<String, dynamic>> traceBatch({',
        'required String batchId,',
        'required String storeId,',
        'if (maxDepth < 0 || maxDepth > 32)',
        '_batchRow(normalizedBatchId, normalizedStoreId)',
        "'manufacturing_input_to_output'",
      ]);
    },
  );

  test(
    "warehouse inventory print maps the selected warehouse and its product balances to PDF",
    () {
      final source = _source('lib/features/inventory/inventory_page_split_03.dart');

      _expectSourceContracts(source, [
        'Future<void> _printWarehouseInventory(',
        'WarehouseInventoryPdfService.printWarehouseInventory(',
        'warehouse: warehouse,',
        'WarehouseInventoryPdfRow(',
        'stock: row.stock,',
        'profile: widget.store.runtime.profile,',
      ]);
    },
  );

  test(
    "transfer order print sends the selected order and store presentation to PDF",
    () {
      final source = _source('lib/features/inventory/warehouse_transfer_page.dart');

      _expectSourceContracts(source, [
        'Future<void> _printOrder(WarehouseTransferOrder order)',
        'WarehouseTransferPdfService.printTransferOrder(',
        'order: order,',
        'profile: widget.store.runtime.profile,',
        'locale: Localizations.localeOf(context),',
      ]);
    },
  );

  test(
    "expiry batch CSV export requires report permission and exports the filtered rows",
    () {
      final source = _source('lib/features/inventory/inventory_page_split_01.dart');

      _expectSourceContracts(source, [
        'AppPermission.reportsExport',
        'onPressed: rows.isEmpty || !canExport',
        'SqlResultExportService.exportRows(',
        "format: 'csv',",
        "baseFileName: 'ventio-inventory-batches',",
      ]);
    },
  );

  test(
    "expiry batch list exposes product, batch, warehouse, quantity, status, source and dates",
    () {
      final source = _source('lib/features/inventory/inventory_page_split_01.dart');

      _expectSourceContracts(source, [
        'LocalDatabaseService.getInventoryBatchReportFromSqlite()',
        "row['productName']",
        "row['supplierBatchNumber']",
        "row['warehouseId']",
        "row['quantity']",
        "row['status']",
        "row['sourceType']",
        "row['expirationDate']",
        "row['receivedAt']",
      ]);
    },
  );

  test(
    "transfer draft product addition deduplicates products and respects available selected-unit quantity",
    () {
      final source = _source('lib/features/inventory/warehouse_transfer_page.dart');

      _expectSourceContracts(source, [
        'final existing = _cart.indexWhere((item) => item.product.id == product.id);',
        'item.availableInSelectedUnit',
        'current + 1 <= max + 0.0000001',
        'final available = _sourceBalances[product.id] ?? 0;',
        'selectedUnitId: unit.id,',
      ]);
    },
  );

  test(
    "transfer draft removal disposes the line controller and removes only the selected row",
    () {
      final source = _source('lib/features/inventory/warehouse_transfer_page.dart');

      _expectSourceContracts(source, [
        'void _removeItem(int index)',
        'final item = _cart.removeAt(index);',
        'item.dispose();',
        'setState(() {});',
      ]);
    },
  );

  test(
    "transfer draft line uses the selected sale unit and rejects nonpositive or overstock quantities",
    () {
      final source = _source('lib/features/inventory/warehouse_transfer_page.dart');

      _expectSourceContracts(source, [
        'item.selectedUnitId = value',
        'item.enteredQuantity',
        'item.baseQuantity > item.availableBase + 0.0000001',
        'unit.conversionToBase',
        'quantityController: item.quantityController',
      ]);
    },
  );

  test(
    "waste and loss report opens the selected movement details and guards deletion by movement type",
    () {
      final source = _source('lib/features/inventory/inventory_page_split_06.dart');

      _expectSourceContracts(source, [
        'movement.quantity.abs()',
        'movement.value',
        'onTap: () => _showWasteLossDetails(',
        '_hasWasteReversal(store, movement)',
        "movement.type == 'inventory_loss'",
        'onDelete: onDelete,',
      ]);
    },
  );

  test(
    "inventory costing settings show the fixed batch method, active method and latest five history rows",
    () {
      final source = _source('lib/features/settings/settings_page_sections.dart');

      _expectSourceContracts(source, [
        'Widget _inventoryCostingCard(BuildContext context)',
        'final method = store.inventory.inventoryCostingMethod;',
        'tr.text(\'unified_batch_fixed_desc\')',
        '_costingMethodTitle(tr, method)',
        'store.catalog.costingMethodHistory.reversed.take(5)',
      ]);
    },
  );
}
