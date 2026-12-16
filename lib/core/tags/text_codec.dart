import 'dart:convert';
import 'dart:typed_data';

/// Декодирование текста из тегов, включая типичную беду скачанных файлов:
/// кириллица в CP1251, записанная в поле, объявленное как ISO-8859-1.
class TextCodec {
  static const _cp1251High = // 0x80..0xBF
      'ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—�™љ›њќћџ ЎўЈ¤Ґ¦§Ё©Є«¬­®Ї°±Ііґµ¶·ё№є»јЅѕї';

  static String decodeCp1251(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      if (b < 0x80) {
        sb.writeCharCode(b);
      } else if (b < 0xC0) {
        sb.write(_cp1251High[b - 0x80]);
      } else {
        sb.writeCharCode(0x0410 + (b - 0xC0)); // А..я
      }
    }
    return sb.toString();
  }

  /// «Латиница», которая на деле может быть CP1251 или даже UTF-8.
  static String decodeLegacy(List<int> bytes) {
    if (bytes.every((b) => b < 0x80)) return String.fromCharCodes(bytes);
    // Иногда в поле с кодировкой 0 лежит UTF-8.
    try {
      return utf8.decode(bytes);
    } on FormatException {
      // не UTF-8
    }
    final high = bytes.where((b) => b >= 0x80).toList();
    final cyr = high.where((b) => b >= 0xC0 || b == 0xA8 || b == 0xB8).length;
    if (cyr * 10 >= high.length * 7) return decodeCp1251(bytes);
    return latin1.decode(bytes);
  }

  static String decodeUtf16(List<int> bytes, {bool? bigEndian}) {
    var start = 0;
    var be = bigEndian ?? false;
    if (bytes.length >= 2) {
      if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
        be = false;
        start = 2;
      } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
        be = true;
        start = 2;
      }
    }
    final units = <int>[];
    for (var i = start; i + 1 < bytes.length; i += 2) {
      units.add(be ? (bytes[i] << 8) | bytes[i + 1] : bytes[i] | (bytes[i + 1] << 8));
    }
    return String.fromCharCodes(units);
  }

  /// UTF-16LE с BOM — то, что понимает любой проигрыватель с ID3v2.3.
  static Uint8List encodeUtf16Bom(String s) {
    final b = BytesBuilder();
    b.add([0xFF, 0xFE]);
    for (final u in s.codeUnits) {
      b.add([u & 0xFF, u >> 8]);
    }
    return b.toBytes();
  }

  static String clean(String s) =>
      s.replaceAll('\u0000', '').replaceAll('﻿', '').trim();
}
