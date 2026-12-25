import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _snapshotJsonKey = 'posted_snapshot_json';

String _legacySnapshot(String logoData, String saleId) =>
    jsonEncode(<String, Object?>{
      'schemaVersion': 2,
      'documentType': 'sale',
      'documentId': saleId,
      'storeProfile': <String, Object?>{
        'profileJson': <String, Object?>{
          'name': 'W3 Historical Snapshot Store',
          'logoDataBase64': logoData,
        },
      },
    });

Future<String> _readSnapshot(String saleId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT posted_snapshot_json FROM sales WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(saleId)],
  ).getSingle();
  return row.read<String>(_snapshotJsonKey);
}

Future<String> _readStoreProfile() async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT value FROM settings WHERE key = 'store_profile_v5'",
  ).getSingle();
  return row.read<String>('value');
}

Future<void> _initializeFreshStore() async {
  final reopened = AppStore();
  try {
    await reopened.initialize(hydrateHeavyData: false);
  } finally {
    reopened.dispose();
  }
}

Future<void> _initializeFreshStoresConcurrently() async {
  final first = AppStore();
  final second = AppStore();
  try {
    await Future.wait<void>(<Future<void>>[
      first.initialize(hydrateHeavyData: false),
      second.initialize(hydrateHeavyData: false),
    ]);
  } finally {
    first.dispose();
    second.dispose();
  }
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-AUX062-NORMAL
  // AUD-T01C-M01-W3-AUX062-INVALID_BOUNDARY
  // AUD-T01C-M01-W3-AUX062-PHYSICAL_READS_WRITES
  // AUD-T01C-M01-W3-AUX062-CROSS_MODULE
  // AUD-T01C-M01-W3-AUX062-RETRY_IDEMPOTENCY
  // AUD-T01C-M01-W3-AUX062-CONCURRENCY
  // AUD-T01C-M01-W3-AUX062-FAILURE_ATOMICITY
  test('startup compacts snapshot logo bytes and preserves the historical asset transactionally',
      () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    await store.catalog.addOrUpdateProduct(Product(
      id: 'm01-w3-aux062-product',
      code: 'W3-AUX062',
      name: 'W3 Snapshot Product',
      price: 10,
      cost: 4,
      stock: 4,
      category: 'Audit',
    ));
    final sale = await store.commerce.createSale(
      customerName: 'W3 Snapshot Customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: 'm01-w3-aux062-product',
          productName: 'W3 Snapshot Product',
          unitPrice: 10,
          quantity: 1,
        ),
      ],
    );
    final db = SqliteMigrationManager.database!;
    const logo = 'AQIDBA==';
    final legacy = _legacySnapshot(logo, sale.id);
    await db.customUpdate(
      'UPDATE sales SET posted_snapshot_json = ? WHERE id = ?',
      variables: <Variable<Object>>[
        Variable<String>(legacy),
        Variable<String>(sale.id),
      ],
    );

    await _initializeFreshStoresConcurrently();
    final compacted = await _readSnapshot(sale.id);
    expect(compacted, isNot(legacy));
    final decoded = jsonDecode(compacted) as Map<String, dynamic>;
    final profileJson = (decoded['storeProfile'] as Map<String, dynamic>)
        ['profileJson'] as Map<String, dynamic>;
    final assetId = StoreProfile.logoAssetIdForData(logo);
    expect(profileJson.containsKey('logoDataBase64'), isFalse);
    expect(profileJson['logoAssetId'], assetId);
    expect(decoded['schemaVersion'], 3);

    final persistedProfileBeforeRetry = jsonDecode(await _readStoreProfile())
        as Map<String, dynamic>;
    final historicalAssets = persistedProfileBeforeRetry
        ['historicalLogoAssetsBase64'] as Map<String, dynamic>;
    expect(historicalAssets[assetId], logo);
    await _initializeFreshStore();
    expect(await _readSnapshot(sale.id), compacted);
    final persistedProfileAfterRetry = jsonDecode(await _readStoreProfile())
        as Map<String, dynamic>;
    expect(
      (persistedProfileAfterRetry['historicalLogoAssetsBase64']
          as Map<String, dynamic>)[assetId],
      logo,
    );

    const malformed = '{"logoDataBase64":';
    await db.customUpdate(
      'UPDATE sales SET posted_snapshot_json = ? WHERE id = ?',
      variables: <Variable<Object>>[
        Variable<String>(malformed),
        Variable<String>(sale.id),
      ],
    );
    await _initializeFreshStore();
    expect(await _readSnapshot(sale.id), malformed);

    await db.customUpdate(
      'UPDATE sales SET posted_snapshot_json = ? WHERE id = ?',
      variables: <Variable<Object>>[
        Variable<String>(legacy),
        Variable<String>(sale.id),
      ],
    );
    final profileBeforeInjectedFailure = await _readStoreProfile();
    await db.customStatement('''
      CREATE TRIGGER m01_w3_aux062_reject_snapshot_compaction
      BEFORE UPDATE OF posted_snapshot_json ON sales
      WHEN NEW.id = '${sale.id}'
      BEGIN
        SELECT RAISE(ABORT, 'M01 W3 snapshot compaction failure witness');
      END
    ''');
    await _initializeFreshStore();
    expect(await _readSnapshot(sale.id), legacy);
    expect(await _readStoreProfile(), profileBeforeInjectedFailure);
    await db.customStatement(
        'DROP TRIGGER m01_w3_aux062_reject_snapshot_compaction');
  });

  // AUD-T01C-M01-W3-AUX062-RESTART
  test('snapshot logo compaction survives closing and reopening SQLite',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(Product(
      id: 'm01-w3-aux062-restart-product',
      code: 'W3-AUX062-RESTART',
      name: 'W3 Restart Snapshot Product',
      price: 10,
      cost: 4,
      stock: 4,
      category: 'Audit',
    ));
    final sale = await store.commerce.createSale(
      customerName: 'W3 Restart Snapshot Customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: 'm01-w3-aux062-restart-product',
          productName: 'W3 Restart Snapshot Product',
          unitPrice: 10,
          quantity: 1,
        ),
      ],
    );
    const logo = 'BQYHCA==';
    final legacy = _legacySnapshot(logo, sale.id);
    await SqliteMigrationManager.database!.customUpdate(
      'UPDATE sales SET posted_snapshot_json = ? WHERE id = ?',
      variables: <Variable<Object>>[
        Variable<String>(legacy),
        Variable<String>(sale.id),
      ],
    );

    await support.shutdownPhase5SqliteStoreForTesting();
    final reopened =
        await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    final reopenedDb = SqliteMigrationManager.database;
    if (!reopened.sqliteFoundationReady || reopenedDb == null) {
      throw StateError('The isolated snapshot database did not reopen.');
    }
    await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDb);
    await LocalDatabaseService.initialize();
    final freshStore = AppStore();
    try {
      await freshStore.initialize(hydrateHeavyData: false);
    } finally {
      freshStore.dispose();
    }

    final compacted = await _readSnapshot(sale.id);
    expect(compacted, isNot(legacy));
    final snapshot = jsonDecode(compacted) as Map<String, dynamic>;
    expect(snapshot['schemaVersion'], 3);
    final profileJson = (snapshot['storeProfile'] as Map<String, dynamic>)
        ['profileJson'] as Map<String, dynamic>;
    final assetId = StoreProfile.logoAssetIdForData(logo);
    expect(profileJson['logoAssetId'], assetId);
    expect(profileJson.containsKey('logoDataBase64'), isFalse);
    final persistedProfile = jsonDecode(await _readStoreProfile())
        as Map<String, dynamic>;
    expect(
      (persistedProfile['historicalLogoAssetsBase64']
          as Map<String, dynamic>)[assetId],
      logo,
    );
  });
}
