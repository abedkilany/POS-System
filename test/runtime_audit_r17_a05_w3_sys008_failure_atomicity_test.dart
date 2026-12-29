import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _productId = 'r17-a05-w3-sys008-reset-product';
const _abortMessage = 'R17-A05-W3-13 injected products_v4 reset failure';

Future<Map<String, Object?>> _localValue(M03Fixture fixture, String key) async {
  final row = await fixture.database.customSelect(
    'SELECT key, value FROM local_key_values WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).getSingle();
  return row.data;
}

Future<Map<String, Object?>> _productRow(M03Fixture fixture) async {
  final row = await fixture.database.customSelect(
    'SELECT * FROM products WHERE id = ?',
    variables: const <Variable<Object>>[
      Variable<String>(_productId),
    ],
  ).getSingle();
  return row.data;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A05-W3-13 SYS-008 reset failure leaves durable product and rotated identity split',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(
        Product(
          id: _productId,
          code: 'R17-A05-W3-RESET-FAIL',
          name: 'Factory reset failure fixture',
          price: 19,
          cost: 7,
          stock: 3,
          category: 'Audit',
        ),
      );

      final beforeProduct = await _productRow(fixture);
      expect(beforeProduct['id'], _productId);
      expect(beforeProduct['deleted_at'], '');
      final beforeIdentity = await _localValue(fixture, 'app_identity_v1');
      final beforeDeviceId = await _localValue(fixture, 'sync_device_id_v1');
      final identityBefore = store.runtime.identity;

      await fixture.database.customStatement('''
        CREATE TRIGGER r17_a05_w3_abort_products_reset
        BEFORE UPDATE ON products
        WHEN OLD.id = '$_productId' AND NEW.deleted_at != OLD.deleted_at
        BEGIN
          SELECT RAISE(ABORT, '$_abortMessage');
        END
      ''');

      Object? resetError;
      try {
        await store.recovery.factoryResetLocalDevice(enforcePermission: false);
      } catch (error) {
        resetError = error;
      }
      expect(resetError, isNotNull);
      expect(resetError.toString(), contains(_abortMessage));

      // The reset mutates live identity/catalog state and commits the identity
      // keys before the later products_v4 write aborts. These independent
      // SQLite reads expose that boundary without claiming compensation.
      expect(store.catalog.products, isEmpty);
      expect(store.runtime.identity.deviceId, isNot(identityBefore.deviceId));
      expect(store.runtime.identity.deviceRole.name, 'standalone');
      final identityAfter = await _localValue(fixture, 'app_identity_v1');
      final deviceIdAfter = await _localValue(fixture, 'sync_device_id_v1');
      expect(identityAfter, isNot(equals(beforeIdentity)));
      expect(deviceIdAfter, isNot(equals(beforeDeviceId)));
      final decodedIdentity = jsonDecode(identityAfter['value']! as String)
          as Map<String, dynamic>;
      expect(decodedIdentity['deviceId'], store.runtime.identity.deviceId);
      expect(deviceIdAfter['value'], store.runtime.identity.deviceId);

      final afterProduct = await _productRow(fixture);
      expect(afterProduct, equals(beforeProduct));
      expect(afterProduct['deleted_at'], '');
      await fixture.database.customStatement(
        'DROP TRIGGER r17_a05_w3_abort_products_reset',
      );
    },
  );
}
