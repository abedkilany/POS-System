import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/manufacturing_pdf_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

bool _hasPdfHeader(List<int> bytes) =>
    bytes.length >= 4 && String.fromCharCodes(bytes.take(4)) == '%PDF';

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  test(
    'AUD-T01C-M02-W1-MFG-011 valid and zero-output recipes produce PDFs',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-print-component',
        code: 'M02-W1-PRINT-COMP',
        name: 'M02 W1 print component',
        stock: 0,
        cost: 7,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-print-output',
        code: 'M02-W1-PRINT-OUTPUT',
        name: 'M02 W1 print output',
        stock: 0,
        cost: 0,
      ));
      final bom = await store.inventory.createBillOfMaterials(
        name: 'M02 W1 printable recipe',
        outputProductId: 'm02-w1-print-output',
        outputQuantity: 2,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'm02-w1-print-component',
            productName: '',
            quantity: 3,
            unitCost: 0,
          ),
        ],
      );
      final database = SqliteMigrationManager.database!;
      final before = await database.customSelect(
        'SELECT COUNT(*) AS n FROM bill_of_materials_lines WHERE bill_of_material_id = ?',
        variables: [Variable<String>(bom.id)],
      ).getSingle();

      final validPdf = await ManufacturingPdfService.buildBillOfMaterialsPdf(
        bom: await store.inventory.estimateBillOfMaterialsSnapshot(bom),
        profile: store.runtime.profile,
      );
      final zeroOutputPdf = await ManufacturingPdfService.buildBillOfMaterialsPdf(
        bom: bom.copyWith(outputQuantity: 0),
        profile: store.runtime.profile,
      );

      expect(_hasPdfHeader(validPdf), isTrue);
      expect(validPdf.length, greaterThan(500));
      expect(_hasPdfHeader(zeroOutputPdf), isTrue);
      final after = await database.customSelect(
        'SELECT COUNT(*) AS n FROM bill_of_materials_lines WHERE bill_of_material_id = ?',
        variables: [Variable<String>(bom.id)],
      ).getSingle();
      expect(after.data['n'], before.data['n']);
      expect(bom.outputQuantity, 2);
    },
  );
}
