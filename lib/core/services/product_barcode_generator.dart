/// Generates product barcodes and reserves each result for this app session.
///
/// Draft forms use [shared] so overlapping product, unit, and purchase drafts
/// cannot receive the same generated barcode before either is saved.
class ProductBarcodeGenerator {
  ProductBarcodeGenerator({int Function()? microsecondClock})
      : _microsecondClock = microsecondClock ?? _systemMicroseconds;

  static final ProductBarcodeGenerator shared = ProductBarcodeGenerator();

  final int Function() _microsecondClock;
  final Set<String> _reserved = <String>{};

  String generate({Iterable<String> existingBarcodes = const <String>[]}) {
    final used = <String>{
      ...existingBarcodes
          .map((value) => value.trim().toLowerCase())
          .where((value) => value.isNotEmpty),
      ..._reserved,
    };
    var seed = _microsecondClock() % 1000000000000;
    while (true) {
      final body = seed.toString().padLeft(12, '0');
      var sum = 0;
      for (var index = 0; index < body.length; index++) {
        sum += int.parse(body[index]) * (index.isEven ? 1 : 3);
      }
      final barcode = '$body${(10 - sum % 10) % 10}';
      if (used.add(barcode.toLowerCase())) {
        _reserved.add(barcode.toLowerCase());
        return barcode;
      }
      seed = (seed + 1) % 1000000000000;
    }
  }

  static int _systemMicroseconds() => DateTime.now().microsecondsSinceEpoch;
}
