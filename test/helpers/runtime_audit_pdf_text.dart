import 'dart:convert';
import 'dart:io';

String _utf16be(String hex) {
  final clean = hex.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
  final units = <int>[];
  for (var index = 0; index + 3 < clean.length; index += 4) {
    units.add(int.parse(clean.substring(index, index + 4), radix: 16));
  }
  return String.fromCharCodes(units);
}

Map<String, String> _readToUnicodeMap(String cmap) {
  final result = <String, String>{};
  for (final section in RegExp(
    r'beginbfchar(.*?)endbfchar',
    dotAll: true,
  ).allMatches(cmap)) {
    for (final pair in RegExp(
      r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>',
    ).allMatches(section.group(1)!)) {
      result[pair.group(1)!.toUpperCase()] = _utf16be(pair.group(2)!);
    }
  }
  for (final section in RegExp(
    r'beginbfrange(.*?)endbfrange',
    dotAll: true,
  ).allMatches(cmap)) {
    for (final range in RegExp(
      r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>',
    ).allMatches(section.group(1)!)) {
      final start = int.parse(range.group(1)!, radix: 16);
      final end = int.parse(range.group(2)!, radix: 16);
      final destination = int.parse(range.group(3)!, radix: 16);
      final sourceWidth = range.group(1)!.length;
      final destinationWidth = range.group(3)!.length;
      for (var offset = 0; start + offset <= end; offset++) {
        result[(start + offset).toRadixString(16).padLeft(sourceWidth, '0').toUpperCase()] =
            _utf16be((destination + offset)
                .toRadixString(16)
                .padLeft(destinationWidth, '0'));
      }
    }
    for (final range in RegExp(
      r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*\[(.*?)\]',
      dotAll: true,
    ).allMatches(section.group(1)!)) {
      final start = int.parse(range.group(1)!, radix: 16);
      final sourceWidth = range.group(1)!.length;
      final destinations = RegExp(r'<([0-9A-Fa-f]+)>')
          .allMatches(range.group(3)!)
          .map((match) => match.group(1)!)
          .toList(growable: false);
      for (var offset = 0; offset < destinations.length; offset++) {
        result[(start + offset).toRadixString(16).padLeft(sourceWidth, '0').toUpperCase()] =
            _utf16be(destinations[offset]);
      }
    }
  }
  return result;
}

String _decodeHexText(String hex, Map<String, String> cmap) {
  final clean = hex.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();
  if (cmap.isEmpty) {
    final bytes = <int>[];
    for (var index = 0; index + 1 < clean.length; index += 2) {
      bytes.add(int.parse(clean.substring(index, index + 2), radix: 16));
    }
    return latin1.decode(bytes, allowInvalid: true);
  }
  final widths = cmap.keys.map((key) => key.length).toSet().toList()..sort();
  final decoded = StringBuffer();
  var offset = 0;
  while (offset < clean.length) {
    var matched = false;
    for (final width in widths.reversed) {
      if (offset + width > clean.length) continue;
      final code = clean.substring(offset, offset + width);
      final value = cmap[code];
      if (value == null) continue;
      decoded.write(value);
      offset += width;
      matched = true;
      break;
    }
    if (!matched) offset += 2;
  }
  return decoded.toString();
}

/// Reads text from the project's generated fixture PDFs, including Flate
/// streams and their font ToUnicode maps.
String decodeRuntimeAuditPdfText(List<int> bytes) {
  final raw = latin1.decode(bytes, allowInvalid: true);
  final objectBodies = <String, String>{};
  final integerObjects = <String, int>{};
  for (final object in RegExp(
    r'(\d+)\s+\d+\s+obj\b(.*?)endobj',
    dotAll: true,
  ).allMatches(raw)) {
    final id = object.group(1)!;
    final body = object.group(2)!;
    objectBodies[id] = body;
    final integerBody = RegExp(r'^\s*(\d+)\s*$').firstMatch(body);
    if (integerBody != null) integerObjects[id] = int.parse(integerBody.group(1)!);
  }

  final streamByObject = <String, String>{};
  var cursor = 0;
  final streamHeader = RegExp(r'>>\s*stream\r?\n');
  final objectHeader = RegExp(r'(?:^|\n)(\d+)\s+\d+\s+obj\b');
  while (true) {
    final markers = streamHeader.allMatches(raw, cursor).iterator;
    if (!markers.moveNext()) break;
    final marker = markers.current;
    final headers = objectHeader.allMatches(raw.substring(cursor, marker.start));
    if (headers.isEmpty) {
      throw const FormatException('PDF stream object is missing.');
    }
    final object = headers.last;
    final dictionary = raw.substring(cursor + object.end, marker.start);
    final lengthMatch = RegExp(
      r'/Length\s+(\d+)(?:\s+\d+\s+R)?\b',
    ).firstMatch(dictionary);
    if (lengthMatch == null) {
      throw const FormatException('PDF stream length is missing.');
    }
    final indirectLength = RegExp(
      r'/Length\s+(\d+)\s+\d+\s+R\b',
    ).firstMatch(dictionary);
    final length = indirectLength == null
        ? int.parse(lengthMatch.group(1)!)
        : integerObjects[indirectLength.group(1)] ??
            (throw const FormatException('Indirect PDF stream length is missing.'));
    final streamStart = marker.end;
    final streamEnd = streamStart + length;
    if (streamEnd > bytes.length) {
      throw const FormatException('PDF stream is truncated.');
    }
    final streamBytes = bytes.sublist(streamStart, streamEnd);
    final decoded = dictionary.contains('/FlateDecode')
        ? ZLibDecoder().convert(streamBytes)
        : streamBytes;
    streamByObject[object.group(1)!] = latin1.decode(decoded, allowInvalid: true);
    cursor = streamEnd;
  }

  final cmapByFontId = <String, Map<String, String>>{};
  for (final entry in objectBodies.entries) {
    final toUnicode = RegExp(r'/ToUnicode\s+(\d+)\s+\d+\s+R')
        .firstMatch(entry.value);
    if (toUnicode == null) continue;
    final cmapStream = streamByObject[toUnicode.group(1)];
    if (cmapStream != null) {
      cmapByFontId[entry.key] = _readToUnicodeMap(cmapStream);
    }
  }

  final fontMapByName = <String, Map<String, String>>{};
  final contentObjectIds = <String>{};
  for (final object in objectBodies.values) {
    for (final font in RegExp(r'/(F\w+)\s+(\d+)\s+\d+\s+R')
        .allMatches(object)) {
      final cmap = cmapByFontId[font.group(2)];
      if (cmap != null) fontMapByName[font.group(1)!] = cmap;
    }
  }
  for (final object in objectBodies.entries) {
    final body = object.value;
    if (!RegExp(r'/Type\s*/Page\b').hasMatch(body)) continue;
    for (final content in RegExp(r'/Contents\s+(\d+)\s+\d+\s+R')
        .allMatches(body)) {
      contentObjectIds.add(content.group(1)!);
    }
    final contentArray = RegExp(r'/Contents\s*\[([^\]]*)\]').firstMatch(body);
    if (contentArray != null) {
      for (final reference in RegExp(r'(\d+)\s+\d+\s+R')
          .allMatches(contentArray.group(1)!)) {
        contentObjectIds.add(reference.group(1)!);
      }
    }
  }

  final text = StringBuffer();
  for (final objectId in contentObjectIds) {
    final content = streamByObject[objectId];
    if (content == null) continue;
    var fontName = '';
    final tokens = RegExp(
      r'/(F\w+)\s+[\d.]+\s+Tf|<([0-9A-Fa-f]+)>\s*Tj|\(((?:\\.|[^\\)])*)\)\s*Tj|\[((?:.|\n)*?)\]\s*TJ',
      dotAll: true,
    ).allMatches(content);
    for (final token in tokens) {
      if (token.group(1) != null) {
        fontName = token.group(1)!;
      } else if (token.group(2) != null) {
        text.write(_decodeHexText(
          token.group(2)!,
          fontMapByName[fontName] ?? const <String, String>{},
        ));
      } else if (token.group(3) != null) {
        text.write(token.group(3)!
            .replaceAll(r'\(', '(')
            .replaceAll(r'\)', ')')
            .replaceAll(r'\\', '\\'));
      } else if (token.group(4) != null) {
        final array = token.group(4)!;
        for (final part in RegExp(r'<([0-9A-Fa-f]+)>|\(((?:\\.|[^\\)])*)\)')
            .allMatches(array)) {
          if (part.group(1) != null) {
            text.write(_decodeHexText(
              part.group(1)!,
              fontMapByName[fontName] ?? const <String, String>{},
            ));
          } else {
            text.write(part.group(2));
          }
        }
      }
      text.write(' ');
    }
  }
  return text.toString();
}
