import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('SYS-003 replaying the same merge keeps one updated product', () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const productId = 'm03-backup-merge-replay-product';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: 'Before merge replay',
        code: 'M03-MERGE-REPLAY',
        price: 10,
        cost: 4,
        stock: 3,
        category: 'M03',
        updatedAt: DateTime.utc(2025, 1, 1),
      ),
    );
    final decoded =
        jsonDecode(await fixture.store.recovery.exportBackupJson())
            as Map<String, dynamic>;
    final incomingRows = (decoded['products'] as List<dynamic>).cast<Map>();
    final incoming = incomingRows.singleWhere((row) => row['id'] == productId);
    incoming['name'] = 'Incoming merged value';
    incoming['updatedAt'] = DateTime.utc(2035, 1, 1).toIso8601String();
    final backup = jsonEncode(decoded);

    await fixture.store.recovery.mergeBackupJson(backup);
    await fixture.store.recovery.mergeBackupJson(backup);

    final merged = fixture.store.catalog.allProductsForDiagnostics
        .where((product) => product.id == productId)
        .toList();
    expect(merged, hasLength(1));
    expect(merged.single.name, 'Incoming merged value');
    final stored = await fixture.database
        .customSelect(
          "SELECT value FROM local_key_values WHERE key = 'products_v4'",
        )
        .getSingle();
    final durableProducts =
        (jsonDecode(stored.read<String>('value')) as List).cast<Map>();
    final durableMatches =
        durableProducts.where((row) => row['id'] == productId).toList();
    expect(durableMatches, hasLength(1));
    expect(durableMatches.single['name'], 'Incoming merged value');
  });
}
