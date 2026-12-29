import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'AUD-T01C-R17-PUR001-DIALOG-01 purchase dialog persists and reuses create intent identity',
    () {
      final source = File(
        'lib/features/purchases/purchases_page_dialog_actions_02.dart',
      ).readAsStringSync();
      final createRouteStart = source.indexOf('} else {\n        const note =');
      final createRouteEnd = source.indexOf(
        '\n      }\n      if (dialogContext.mounted)',
        createRouteStart,
      );
      expect(createRouteStart, greaterThanOrEqualTo(0));
      expect(createRouteEnd, greaterThan(createRouteStart));
      final createRoute = source.substring(createRouteStart, createRouteEnd);

      expect(source, contains('pending_purchase_create_v1_'));
      expect(source, contains('identity.storeId'));
      expect(source, contains('identity.branchId'));
      expect(source, contains('identity.deviceId'));
      expect(source, contains('security.activeUser?.id'));
      expect(source, contains('_purchaseCreateFingerprint('));
      expect(source, contains('persistedFingerprint == fingerprint'));
      expect(source, contains('_purchaseDialogSaveInFlight[this] == true'));
      expect(
        createRoute.indexOf('await LocalDatabaseService.setString('),
        lessThan(createRoute.indexOf('createPurchase(')),
      );
      expect(createRoute, contains('requestId: requestId'));
      expect(
        source.indexOf('await updateSupplierPricesFromItemsIfNeeded('),
        lessThan(
          source.indexOf('await LocalDatabaseService.deleteString(pendingKey)'),
        ),
      );
    },
  );
}
