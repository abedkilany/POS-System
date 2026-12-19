import 'dart:io';

/// Reads the complete ProductsPage library, including every declared part.
String readProductsPageImplementationSource() {
  const directory = 'lib/features/products';
  final mainFile = File('$directory/products_page.dart');
  final mainSource = mainFile.readAsStringSync().replaceAll('\r\n', '\n');
  final partPattern = RegExp(r"^\s*part\s+'([^']+)';", multiLine: true);
  final buffer = StringBuffer(mainSource);

  for (final match in partPattern.allMatches(mainSource)) {
    final relativePath = match.group(1);
    if (relativePath == null) continue;
    final partSource = File('$directory/$relativePath')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    buffer
      ..writeln('\n// ---- $relativePath ----')
      ..writeln(partSource);
  }

  return buffer.toString();
}

/// Reads the purchase-dialog action that asks before learning supplier prices.
String readPurchaseSupplierPriceUpdateSource() {
  final source = File(
    'lib/features/purchases/purchases_page_dialog_actions_02.dart',
  ).readAsStringSync();
  return source.replaceAll('\r\n', '\n');
}
