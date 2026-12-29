import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  test(
    'single-item transfer UI shares the INV-018 replay writer and witness',
    () {
      final route = _source('lib/features/inventory/inventory_page_split_03.dart');
      final submit = _source('lib/features/inventory/warehouse_transfer_page.dart');
      final replay = _source('test/runtime_audit_r17_inv018_transfer_replay_test.dart');
      final writer = _source('lib/data/app_store_warehouse_cash.dart');

      expect(route, contains('WarehouseTransferPage(store: widget.store)'));
      expect(
        submit,
        contains('widget.store.inventory.createWarehouseTransferOrder('),
      );
      expect(
        submit,
        contains('items: requestItems,\n              requestId: requestId,'),
      );
      expect(
        replay,
        contains('test(\n    \'AUD-T01C-R17-INV018-RI-01'),
      );
      expect(
        replay,
        contains('items: const <WarehouseTransferOrderItem>[\n              WarehouseTransferOrderItem('),
      );
      expect(replay, contains("const requestId = 'r17-transfer-request-1';"));
      expect(writer, contains("_createIntentKey('warehouse_transfer_order', requestId)"));
      expect(writer, contains("'inventory.createTransferOrder', 'sqlite_transaction'"));
    },
  );
}
