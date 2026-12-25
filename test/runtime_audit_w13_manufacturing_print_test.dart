import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/manufacturing_pdf_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-W13-MFG-011-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-011-CALCULATION
  // AUD-T01C-W13-MFG-011-PHYSICAL_READS_WRITES
  // AUD-T01C-W13-MFG-011-CROSS_MODULE
  test('recipe print preparation refreshes catalog costs and builds valid PDF without business writes',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w13-print-raw',
      code: 'W13-PRINT-RAW',
      name: 'Current W13 print material',
      stock: 0,
      cost: 7,
    ));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w13-print-fg',
      code: 'W13-PRINT-FG',
      name: 'Current W13 print output',
      stock: 0,
      cost: 0,
    ));
    final stored = await store.inventory.createBillOfMaterials(
      name: 'W13 PDF recipe',
      outputProductId: 'w13-print-fg',
      outputQuantity: 2,
      components: const <BillOfMaterialsLine>[
        BillOfMaterialsLine(
          productId: 'w13-print-raw',
          productName: 'stale untrusted name',
          quantity: 3,
          unitCost: 0.01,
        ),
      ],
    );
    final before = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM bill_of_materials_lines WHERE bill_of_material_id = ?',
      variables: <Variable<Object>>[Variable<String>(stored.id)],
    ).getSingle();

    final estimated = await store.inventory.estimateBillOfMaterialsSnapshot(stored);
    expect(estimated.outputProductName, 'Current W13 print output');
    expect(estimated.components.single.productName, 'Current W13 print material');
    expect(estimated.components.single.unitCost, 7);
    // Three inputs cost $21; across two outputs, the independent estimate is $10.50 each.
    expect(estimated.unitCost, 10.5);
    final pdf = await ManufacturingPdfService.buildBillOfMaterialsPdf(
      bom: estimated,
      profile: store.runtime.profile,
    );
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    expect(pdf.length, greaterThan(500));

    final zeroOutput = estimated.copyWith(outputQuantity: 0);
    expect(await store.inventory.estimateBillOfMaterialsUnitCost(zeroOutput), 0);
    final zeroOutputPdf = await ManufacturingPdfService.buildBillOfMaterialsPdf(
      bom: zeroOutput,
      profile: store.runtime.profile,
    );
    expect(String.fromCharCodes(zeroOutputPdf.take(4)), '%PDF');
    final negativeOutput = estimated.copyWith(outputQuantity: -2);
    expect(
      await store.inventory.estimateBillOfMaterialsUnitCost(negativeOutput),
      0,
    );
    final negativeOutputPdf = await ManufacturingPdfService.buildBillOfMaterialsPdf(
      bom: negativeOutput,
      profile: store.runtime.profile,
    );
    expect(String.fromCharCodes(negativeOutputPdf.take(4)), '%PDF');
    final after = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM bill_of_materials_lines WHERE bill_of_material_id = ?',
      variables: <Variable<Object>>[Variable<String>(stored.id)],
    ).getSingle();
    expect(after.data['n'], before.data['n']);
  });
}
