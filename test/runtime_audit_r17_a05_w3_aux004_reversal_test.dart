import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _productId = 'r17-a05-w3-aux004-reload-product';
const _liveProductId = 'r17-a05-w3-aux004-live-product';
const _laterProductId = 'r18-aux004-post-cleanup-product';

Future<List<Map<String, Object?>>> _rows(
  String sql, [
  List<Variable<Object>> variables = const <Variable<Object>>[],
]) async {
  final rows = await SqliteMigrationManager.database!
      .customSelect(sql, variables: variables)
      .get();
  return rows.map((row) => row.data).toList(growable: false);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-004 verified pre-cleanup archive restores tombstone and history in isolation',
    () async {
      final directory = await Directory.systemTemp.createTemp('t01c-aux004-reversal-');
      addTearDown(() async => directory.delete(recursive: true));
      final file = File('${directory.path}/origin.sqlite');
      final secureValues = <String, String>{};
      final fixture = await M03Fixture.open(file: file, secureStorageValues: secureValues);
      final store = fixture.store;
      Future<void> addProduct(String id) => store.catalog.addOrUpdateProduct(Product(
        id: id,
        code: id,
        name: id,
        price: 9,
        cost: 3,
        stock: 0,
        category: 'Cleanup recovery fixture',
      ));
      await addProduct(_liveProductId);
      await store.catalog.addOrUpdateProduct(
        Product(
          id: _productId,
          code: 'R17-A05-W3-RELOAD',
          name: 'R17 cleanup in-process reload fixture',
          price: 9,
          stock: 0,
          cost: 2,
          category: 'Audit',
        ),
      );
      await store.catalog.deleteProduct(_productId);
      await store.sync.markAllChangesSynced();

      const productVariables = <Variable<Object>>[Variable<String>(_productId)];
      final durablePreimage = await _rows(
        'SELECT id, deleted_at FROM products WHERE id = ?',
        productVariables,
      );
      expect(durablePreimage, hasLength(1));
      final exactTombstone = durablePreimage.single['deleted_at'];
      expect(exactTombstone, isNotEmpty);
      final historyPreimage = await _rows(
        "SELECT * FROM sync_events WHERE entity_type = 'product' "
        'AND entity_id = ? ORDER BY sequence, created_at, id',
        productVariables,
      );
      expect(historyPreimage, isNotEmpty);
      expect(
        historyPreimage.any((row) => row['operation'] == 'delete'),
        isTrue,
      );

      final removed = await store.sync.cleanupSoftDeletedRecords(
        retention: Duration.zero,
      );
      expect(removed, 1);
      expect(
        store.catalog.allProductsForDiagnostics.any((product) => product.id == _productId),
        isFalse,
      );
      expect(
        await _rows(
          'SELECT id, deleted_at FROM products WHERE id = ?',
          productVariables,
        ),
        isEmpty,
      );
      final receiptRows = await _rows(
        "SELECT value FROM local_key_values "
        "WHERE key = 'tombstone_cleanup_verified_backup_v1'",
      );
      expect(receiptRows, hasLength(1));
      final receipt = jsonDecode(receiptRows.single['value']! as String)
          as Map<String, dynamic>;
      expect(receipt['storeId'], store.runtime.identity.storeId);
      expect(receipt['branchId'], store.runtime.identity.branchId);
      expect(receipt['entityIds'], equals(<String>[_productId]));
      expect(receipt['version'], 2);
      final encryptedBackup = receipt['encryptedBackup'] as String;
      expect(receipt['sha256'], sha256.convert(utf8.encode(encryptedBackup)).toString());
      expect(store.recovery.isEncryptedBackupJson(encryptedBackup), isTrue);
      final backupJson = store.recovery.decryptBackupJson(
        encryptedBackup,
        store.runtime.identity.recoveryKey,
      );
      expect(store.recovery.validateBackupJson(backupJson).isValid, isTrue);
      final payload = jsonDecode(backupJson) as Map<String, dynamic>;
      expect((payload['localDatabaseEntries'] as Map)
          .containsKey('tombstone_cleanup_verified_backup_v1'), isFalse);

      await addProduct(_laterProductId);
      await fixture.close();

      final recovery = await M03Fixture.open();
      expect(identical(recovery.database, fixture.database), isFalse);
      final recoveredStore = recovery.store;
      expect(
        await recoveredStore.security.authorizeSensitiveAction(
          action: SensitiveAction.backupRestore,
          password: M03Fixture.ownerPassword,
        ),
        isTrue,
      );
      await recoveredStore.recovery.importBackupJson(backupJson);
      final recovered = recoveredStore.catalog.allProductsForDiagnostics.singleWhere(
        (product) => product.id == _productId,
      );
      expect(recovered.isDeleted, isTrue);
      expect(recovered.deletedAt?.toIso8601String(), exactTombstone);
      expect(
        recoveredStore.catalog.products.any((product) => product.id == _liveProductId),
        isTrue,
      );
      expect(
        await _rows(
          'SELECT id FROM products WHERE id = ?',
          const <Variable<Object>>[Variable<String>(_liveProductId)],
        ),
        hasLength(1),
      );
      expect(
        await _rows(
          'SELECT id, deleted_at FROM products WHERE id = ?',
          productVariables,
        ),
        equals(durablePreimage),
      );
      expect(
        await _rows(
          "SELECT * FROM sync_events WHERE entity_type = 'product' "
          'AND entity_id = ? ORDER BY sequence, created_at, id',
          productVariables,
        ),
        equals(historyPreimage),
      );
      await recovery.close();
      final original = await M03Fixture.open(file: file, secureStorageValues: secureValues);
      expect(original.store.catalog.productById(_liveProductId), isNotNull);
      expect(original.store.catalog.productById(_laterProductId), isNotNull);
      expect(
        await _rows('SELECT id FROM products WHERE id = ?', productVariables),
        isEmpty,
      );
      expect(
        await _rows(
          "SELECT * FROM sync_events WHERE entity_type = 'product' "
          'AND entity_id = ? ORDER BY sequence, created_at, id',
          productVariables,
        ),
        equals(historyPreimage),
      );
    },
  );
}
