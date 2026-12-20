import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'text_codec.dart';
import 'track_tags.dart';

/// Кадр ID3v2 после снятия unsynchronisation / сжатия.
class Id3Frame {
  /// Идентификатор в нотации ID3v2.3 (кадры v2.2 переименовываются при чтении).
  final String id;
  final Uint8List data;

  /// Кадр нельзя безопасно переписать (зашифрован или неизвестный v2.2).
  final bool opaque;
  Id3Frame(this.id, this.data, {this.opaque = false});
}

class Id3Parsed {
  final int version;
  final List<Id3Frame> frames;

  /// Смещение, с которого начинаются аудиоданные.
  final int audioStart;
  Id3Parsed(this.version, this.frames, this.audioStart);
}

/// Чтение ID3v1/ID3v2.2–2.4 и запись ID3v2.3 (UTF-16) для MP3.
class Id3 {
  static const _v22 = {
    'TT2': 'TIT2', 'TP1': 'TPE1', 'TP2': 'TPE2', 'TAL': 'TALB',
    'TCO': 'TCON', 'TYE': 'TYER', 'TRK': 'TRCK', 'TPA': 'TPOS',
    'COM': 'COMM', 'ULT': 'USLT', 'PIC': 'APIC', 'TEN': 'TENC',
    'WXX': 'WXXX', 'TXX': 'TXXX', 'TCR': 'TCOP', 'TPB': 'TPUB',
    'WAR': 'WOAR', 'WAS': 'WOAS', 'WCM': 'WCOM', 'WPB': 'WPUB',
    'TCM': 'TCOM', 'TP3': 'TPE3', 'TOA': 'TOPE', 'TSS': 'TSSE',
  };

  /// Кадры, которыми управляет редактор напрямую.
  static const managed = {
    'TIT2', 'TIT1', 'TPE1', 'TALB', 'TPE2', 'TCON', 'TYER', 'TDRC', 'TRCK', 'TPOS',
  };

  /// Кадры v2.4, которых нет в v2.3: при перезаписи выбрасываем
  /// (дата переносится в TYER).
  static const _drop24 = {'TDRC', 'TDOR', 'TDRL', 'TDTG', 'TDEN', 'TDAT', 'TIME', 'TRDA'};

  static const _labels = {
    'TENC': 'Кем закодировано', 'TCOP': 'Copyright', 'TPUB': 'Издатель',
    'TCOM': 'Композитор', 'TPE3': 'Дирижёр', 'TOPE': 'Исходный исполнитель',
    'TSSE': 'Кодировщик', 'TBPM': 'BPM', 'TKEY': 'Тональность',
    'TLAN': 'Язык', 'TMED': 'Носитель', 'TSRC': 'ISRC',
    'TIT3': 'Подзаголовок', 'TOAL': 'Исходный альбом',
    'TSOA': 'Сортировка альбома', 'TSOP': 'Сортировка исполнителя',
    'TSOT': 'Сортировка названия', 'TCMP': 'Сборник',
    'WOAR': 'Сайт исполнителя', 'WOAS': 'Сайт источника', 'WCOM': 'Сайт покупки',
    'WPUB': 'Сайт издателя', 'WORS': 'Сайт радио', 'WPAY': 'Сайт оплаты',
    'WCOP': 'Сайт copyright', 'PRIV': 'Приватные данные', 'GEOB': 'Вложенный объект',
    'UFID': 'ID файла', 'MCDI': 'ID компакт-диска', 'PCNT': 'Счётчик',
    'POPM': 'Рейтинг',
  };

  // ---------------------------------------------------------------- чтение

  static int _syncsafe(List<int> b, int o) =>
      (b[o] & 0x7f) << 21 | (b[o + 1] & 0x7f) << 14 | (b[o + 2] & 0x7f) << 7 | (b[o + 3] & 0x7f);
  static int _be32(List<int> b, int o) => b[o] << 24 | b[o + 1] << 16 | b[o + 2] << 8 | b[o + 3];

  static Uint8List _deunsync(List<int> b) {
    final out = BytesBuilder(copy: false);
    final buf = Uint8List(b.length);
    var n = 0;
    for (var i = 0; i < b.length; i++) {
      buf[n++] = b[i];
      if (b[i] == 0xFF && i + 1 < b.length && b[i + 1] == 0x00) i++;
    }
    out.add(Uint8List.sublistView(buf, 0, n));
    return out.toBytes();
  }

  /// Разбирает ID3v2 в начале [bytes]. [bytes] может быть только заголовком
  /// и телом тега (без аудио).
  static Id3Parsed? parse(Uint8List bytes) {
    if (bytes.length < 10 || bytes[0] != 0x49 || bytes[1] != 0x44 || bytes[2] != 0x33) {
      return null;
    }
    final ver = bytes[3];
    if (ver < 2 || ver > 4) return null;
    final flags = bytes[5];
    final size = _syncsafe(bytes, 6);
    final footer = (ver == 4 && flags & 0x10 != 0) ? 10 : 0;
    final end = (10 + size).clamp(10, bytes.length);
    Uint8List body = Uint8List.sublistView(bytes, 10, end);
    if (flags & 0x80 != 0 && ver < 4) body = _deunsync(body);

    var p = 0;
    if (flags & 0x40 != 0 && ver >= 3 && body.length >= 4) {
      // Расширенный заголовок.
      p = ver == 3 ? _be32(body, 0) + 4 : _syncsafe(body, 0);
    }

    final frames = <Id3Frame>[];
    final idLen = ver == 2 ? 3 : 4;
    final hdrLen = ver == 2 ? 6 : 10;
    while (p + hdrLen <= body.length) {
      if (body[p] == 0) break; // padding
      final id = String.fromCharCodes(body.sublist(p, p + idLen));
      if (!RegExp(r'^[A-Z0-9]+$').hasMatch(id)) break;
      int fsize;
      var fflags = 0;
      if (ver == 2) {
        fsize = body[p + 3] << 16 | body[p + 4] << 8 | body[p + 5];
      } else if (ver == 3) {
        fsize = _be32(body, p + 4);
        fflags = body[p + 8] << 8 | body[p + 9];
      } else {
        fsize = _syncsafe(body, p + 4);
        // Старый баг iTunes: в v2.4 размер записан обычным int.
        final plain = _be32(body, p + 4);
        if (plain != fsize && !_looksLikeFrame(body, p + hdrLen + fsize) &&
            _looksLikeFrame(body, p + hdrLen + plain)) {
          fsize = plain;
        }
        fflags = body[p + 8] << 8 | body[p + 9];
      }
      final ds = p + hdrLen;
      if (fsize < 0 || ds + fsize > body.length) break;
      var data = Uint8List.fromList(body.sublist(ds, ds + fsize));
      p = ds + fsize;

      var opaque = false;
      var outId = id;
      if (ver == 2) {
        final mapped = _v22[id];
        if (mapped == null) {
          opaque = true;
        } else {
          outId = mapped;
          if (id == 'PIC') data = _picToApic(data);
        }
      } else if (ver == 3) {
        if (fflags & 0x0040 != 0) opaque = true; // шифрование
        var off = 0;
        if (fflags & 0x0080 != 0) off += 4; // размер до сжатия
        if (fflags & 0x0020 != 0) off += 1; // группа
        if (off > 0 && off <= data.length) data = Uint8List.sublistView(data, off);
        if (fflags & 0x0080 != 0 && !opaque) {
          try {
            data = Uint8List.fromList(zlib.decode(data));
          } catch (_) {
            opaque = true;
          }
        }
      } else {
        if (fflags & 0x0004 != 0) opaque = true; // шифрование
        var off = 0;
        if (fflags & 0x0040 != 0) off += 1; // группа
        if (fflags & 0x0001 != 0) off += 4; // data length indicator
        if (off > 0 && off <= data.length) data = Uint8List.sublistView(data, off);
        if (fflags & 0x0002 != 0) data = _deunsync(data);
        if (fflags & 0x0008 != 0 && !opaque) {
          try {
            data = Uint8List.fromList(zlib.decode(data));
          } catch (_) {
            opaque = true;
          }
        }
      }
      frames.add(Id3Frame(outId, Uint8List.fromList(data), opaque: opaque));
    }
    return Id3Parsed(ver, frames, 10 + size + footer);
  }

  static bool _looksLikeFrame(Uint8List b, int p) {
    if (p == b.length) return true;
    if (p + 4 > b.length) return false;
    if (b[p] == 0) return true;
    return RegExp(r'^[A-Z0-9]{4}$').hasMatch(String.fromCharCodes(b.sublist(p, p + 4)));
  }

  static Uint8List _picToApic(Uint8List d) {
    if (d.length < 5) return d;
    final fmt = String.fromCharCodes(d.sublist(1, 4)).toUpperCase();
    final mime = fmt == 'PNG' ? 'image/png' : 'image/jpeg';
    return (BytesBuilder()
          ..addByte(d[0])
          ..add(mime.codeUnits)
          ..addByte(0)
          ..add(d.sublist(4)))
        .toBytes();
  }

  /// Текст из кадра с байтом кодировки в начале. Возвращает строки,
  /// разделённые терминаторами.
  static List<String> _decodeStrings(int enc, List<int> b) {
    final parts = <List<int>>[];
    if (enc == 1 || enc == 2) {
      var s = 0;
      for (var i = 0; i + 1 < b.length; i += 2) {
        if (b[i] == 0 && b[i + 1] == 0) {
          parts.add(b.sublist(s, i));
          s = i + 2;
        }
      }
      if (s < b.length) parts.add(b.sublist(s));
      return parts
          .map((x) => TextCodec.clean(TextCodec.decodeUtf16(x, bigEndian: enc == 2 ? true : null)))
          .toList();
    }
    var s = 0;
    for (var i = 0; i < b.length; i++) {
      if (b[i] == 0) {
        parts.add(b.sublist(s, i));
        s = i + 1;
      }
    }
    if (s < b.length) parts.add(b.sublist(s));
    return parts
        .map((x) => TextCodec.clean(enc == 3 ? _utf8(x) : TextCodec.decodeLegacy(x)))
        .toList();
  }

  static String _utf8(List<int> b) {
    try {
      return const Utf8Decoder(allowMalformed: true).convert(b);
    } catch (_) {
      return TextCodec.decodeLegacy(b);
    }
  }

  static String? textOf(Id3Frame f) {
    if (f.data.isEmpty) return null;
    final v = _decodeStrings(f.data[0], f.data.sublist(1)).where((s) => s.isNotEmpty).toList();
    if (v.isEmpty) return null;
    return v.join('; ');
  }

  /// COMM / USLT: (описание, текст).
  static (String, String)? langTextOf(Id3Frame f) {
    final d = f.data;
    if (d.length < 4) return null;
    final enc = d[0];
    final rest = d.sublist(4);
    // Отделяем описание: первый терминатор.
    int cut = -1, skip = 1;
    if (enc == 1 || enc == 2) {
      skip = 2;
      for (var i = 0; i + 1 < rest.length; i += 2) {
        if (rest[i] == 0 && rest[i + 1] == 0) {
          cut = i;
          break;
        }
      }
    } else {
      cut = rest.indexOf(0);
    }
    List<int> desc, text;
    if (cut < 0) {
      desc = const [];
      text = rest;
    } else {
      desc = rest.sublist(0, cut);
      text = rest.sublist(cut + skip);
    }
    String dec(List<int> x) => TextCodec.clean(switch (enc) {
          1 => TextCodec.decodeUtf16(x),
          2 => TextCodec.decodeUtf16(x, bigEndian: true),
          3 => _utf8(x),
          _ => TextCodec.decodeLegacy(x),
        });
    // В многострочном тексте терминаторы внутри не нужны.
    return (dec(desc), dec(text).replaceAll('\r\n', '\n').replaceAll('\r', '\n'));
  }

  /// TXXX / WXXX: (описание, значение).
  static (String, String)? userTextOf(Id3Frame f, {bool url = false}) {
    final d = f.data;
    if (d.isEmpty) return null;
    final enc = d[0];
    final strs = _decodeStrings(enc, d.sublist(1));
    if (url) {
      // Значение WXXX всегда в latin1 после описания.
      final rest = d.sublist(1);
      int cut;
      int skip = 1;
      if (enc == 1 || enc == 2) {
        skip = 2;
        cut = -1;
        for (var i = 0; i + 1 < rest.length; i += 2) {
          if (rest[i] == 0 && rest[i + 1] == 0) {
            cut = i;
            break;
          }
        }
      } else {
        cut = rest.indexOf(0);
      }
      final u = cut < 0 ? '' : TextCodec.clean(String.fromCharCodes(rest.sublist(cut + skip)));
      return (strs.isEmpty ? '' : strs.first, u);
    }
    return (strs.isEmpty ? '' : strs.first, strs.length > 1 ? strs.sublist(1).join('; ') : '');
  }

  static CoverArt? coverOf(Id3Frame f) {
    final d = f.data;
    if (d.length < 4) return null;
    final enc = d[0];
    var p = 1;
    final mEnd = d.indexOf(0, p);
    if (mEnd < 0) return null;
    var mime = String.fromCharCodes(d.sublist(p, mEnd)).toLowerCase();
    if (!mime.contains('/')) mime = mime.contains('png') ? 'image/png' : 'image/jpeg';
    p = mEnd + 1;
    p++; // тип картинки
    if (enc == 1 || enc == 2) {
      while (p + 1 < d.length && !(d[p] == 0 && d[p + 1] == 0)) {
        p += 2;
      }
      p += 2;
    } else {
      while (p < d.length && d[p] != 0) {
        p++;
      }
      p++;
    }
    if (p >= d.length) return null;
    return CoverArt(mime, Uint8List.sublistView(d, p));
  }

  static String _genre(String g) {
    // «(17)», «(17)Rock», «17»
    final m = RegExp(r'^\((\d+)\)(.*)$').firstMatch(g);
    if (m != null) {
      final tail = m.group(2)!.trim();
      if (tail.isNotEmpty) return tail;
      return _v1Genre(int.parse(m.group(1)!)) ?? g;
    }
    final n = int.tryParse(g);
    if (n != null) return _v1Genre(n) ?? g;
    return g;
  }

  static String? _v1Genre(int n) => n >= 0 && n < v1Genres.length ? v1Genres[n] : null;

  static TrackTags tagsFrom(Id3Parsed? p, Uint8List? v1) {
    String? title, grouping, artist, album, albumArtist, genre, year, track, disc, comment, lyrics;
    var hasCover = false;
    final extras = <ExtraField>[];
    if (p != null) {
      for (var i = 0; i < p.frames.length; i++) {
        final f = p.frames[i];
        final key = '${f.id}#$i';
        if (f.opaque) {
          extras.add(ExtraField(key, _labels[f.id] ?? f.id, '(двоичные данные)'));
          continue;
        }
        switch (f.id) {
          case 'TIT2':
            title ??= textOf(f);
          case 'TIT1':
            grouping ??= textOf(f);
          case 'TPE1':
            artist ??= textOf(f);
          case 'TALB':
            album ??= textOf(f);
          case 'TPE2':
            albumArtist ??= textOf(f);
          case 'TCON':
            final g = textOf(f);
            if (g != null) genre ??= _genre(g);
          case 'TYER':
          case 'TDRC':
            final y = textOf(f);
            if (y != null && y.length >= 4) year ??= y.substring(0, 4);
          case 'TRCK':
            track ??= textOf(f);
          case 'TPOS':
            disc ??= textOf(f);
          case 'APIC':
            hasCover = true;
          case 'COMM':
            final c = langTextOf(f);
            if (c == null) break;
            if (comment == null && (c.$1.isEmpty || !_isMachineComment(c.$1))) {
              comment = c.$2.isEmpty ? null : c.$2;
            } else {
              extras.add(ExtraField(key, 'Комментарий${c.$1.isEmpty ? '' : ' (${c.$1})'}', c.$2));
            }
          case 'USLT':
            final l = langTextOf(f);
            if (l == null) break;
            if (lyrics == null) {
              lyrics = l.$2.isEmpty ? null : l.$2;
            } else {
              extras.add(ExtraField(key, 'Текст (${l.$1})', l.$2));
            }
          case 'TXXX':
            final t = userTextOf(f);
            if (t != null) extras.add(ExtraField(key, 'TXXX: ${t.$1}', t.$2));
          case 'WXXX':
            final t = userTextOf(f, url: true);
            if (t != null) {
              extras.add(ExtraField(key, t.$1.isEmpty ? 'Ссылка' : 'Ссылка: ${t.$1}', t.$2));
            }
          case 'PRIV':
            final z = f.data.indexOf(0);
            final owner = String.fromCharCodes(f.data.sublist(0, z < 0 ? f.data.length : z));
            extras.add(ExtraField(key, 'PRIV', owner));
          default:
            if (_drop24.contains(f.id)) break;
            String value;
            if (f.id.startsWith('T')) {
              value = textOf(f) ?? '';
            } else if (f.id.startsWith('W')) {
              value = TextCodec.clean(String.fromCharCodes(f.data));
            } else {
              value = '(${f.data.length} байт)';
            }
            extras.add(ExtraField(key, _labels[f.id] ?? f.id, value));
        }
      }
    }
    if (v1 != null) {
      String? s(int o, int n) {
        final raw = v1.sublist(o, o + n);
        final z = raw.indexOf(0);
        final v = TextCodec.clean(TextCodec.decodeLegacy(z < 0 ? raw : raw.sublist(0, z)));
        return v.isEmpty ? null : v;
      }

      title ??= s(3, 30);
      artist ??= s(33, 30);
      album ??= s(63, 30);
      year ??= s(93, 4);
      if (v1[125] == 0 && v1[126] != 0) {
        comment ??= s(97, 28);
        track ??= '${v1[126]}';
      } else {
        comment ??= s(97, 30);
      }
      if (genre == null && v1[127] != 255) genre = _v1Genre(v1[127]);
      if (comment != null) {
        extras.add(ExtraField('ID3V1#0', 'Старый тег ID3v1', '(будет удалён при сохранении)'));
      }
    }
    return TrackTags(
      title: title,
      grouping: grouping,
      artist: artist,
      album: album,
      albumArtist: albumArtist,
      genre: genre,
      year: year,
      trackNumber: track,
      discNumber: disc,
      comment: comment,
      lyrics: lyrics,
      hasCover: hasCover,
      extras: extras,
    );
  }

  static bool _isMachineComment(String desc) {
    final d = desc.toLowerCase();
    return d.startsWith('itun') || d == 'id3v1 comment' || d.startsWith('songs-db');
  }

  /// Быстрое чтение для сканера: читает только тег, не весь файл.
  static TrackTags readFile(RandomAccessFile f) {
    final len = f.lengthSync();
    Id3Parsed? parsed;
    f.setPositionSync(0);
    final head = f.readSync(10);
    if (head.length == 10 && head[0] == 0x49 && head[1] == 0x44 && head[2] == 0x33) {
      final size = _syncsafe(head, 6);
      if (size > 0 && size < 64 * 1024 * 1024) {
        f.setPositionSync(0);
        parsed = parse(f.readSync(10 + size));
      }
    }
    Uint8List? v1;
    if (len >= 128) {
      f.setPositionSync(len - 128);
      final t = f.readSync(128);
      if (t[0] == 0x54 && t[1] == 0x41 && t[2] == 0x47) v1 = t;
    }
    return tagsFrom(parsed, v1);
  }

  static CoverArt? readCover(Uint8List bytes) {
    final p = parse(bytes);
    if (p == null) return null;
    CoverArt? any;
    for (final f in p.frames.where((f) => f.id == 'APIC' && !f.opaque)) {
      final c = coverOf(f);
      if (c == null) continue;
      // Тип 3 — передняя обложка.
      if (f.data.isNotEmpty) {
        final mEnd = f.data.indexOf(0, 1);
        if (mEnd > 0 && mEnd + 1 < f.data.length && f.data[mEnd + 1] == 3) return c;
      }
      any ??= c;
    }
    return any;
  }

  // ----------------------------------------------------------------- запись

  static Uint8List _textFrame(String text) =>
      (BytesBuilder()
            ..addByte(1)
            ..add(TextCodec.encodeUtf16Bom(text)))
          .toBytes();

  static Uint8List _langFrame(String text, {String desc = ''}) => (BytesBuilder()
        ..addByte(1)
        ..add('XXX'.codeUnits)
        ..add(TextCodec.encodeUtf16Bom(desc))
        ..add([0, 0])
        ..add(TextCodec.encodeUtf16Bom(text)))
      .toBytes();

  /// Пересобирает MP3: новый тег ID3v2.3 + исходные аудиоданные, без ID3v1.
  static Uint8List rebuild(Uint8List file, TagUpdate u) {
    final parsed = parse(file);
    var audioStart = parsed?.audioStart ?? 0;
    if (audioStart > file.length) audioStart = file.length;
    var audioEnd = file.length;
    if (audioEnd - audioStart >= 128 &&
        file[audioEnd - 128] == 0x54 &&
        file[audioEnd - 127] == 0x41 &&
        file[audioEnd - 126] == 0x47) {
      audioEnd -= 128;
    }

    final out = <(String, Uint8List)>[];
    final t = u.tags;
    void text(String id, String? v) {
      if (v != null && v.trim().isNotEmpty) out.add((id, _textFrame(v.trim())));
    }

    text('TIT2', t.title);
    text('TIT1', t.grouping);
    text('TPE1', t.artist);
    text('TALB', t.album);
    text('TPE2', t.albumArtist);
    text('TCON', t.genre);
    text('TYER', t.year);
    text('TRCK', t.trackNumber);
    text('TPOS', t.discNumber);
    if (t.comment != null && t.comment!.trim().isNotEmpty) {
      out.add(('COMM', _langFrame(t.comment!.trim())));
    }
    if (t.lyrics != null && t.lyrics!.trim().isNotEmpty) {
      out.add(('USLT', _langFrame(t.lyrics!.trim())));
    }

    var firstComm = true, firstUslt = true;
    if (parsed != null) {
      for (var i = 0; i < parsed.frames.length; i++) {
        final f = parsed.frames[i];
        final key = '${f.id}#$i';
        if (managed.contains(f.id) || _drop24.contains(f.id)) continue;
        if (f.opaque || u.removeExtras.contains(key)) continue;
        if (f.id == 'APIC') {
          if (!u.dropOldCover) out.add(('APIC', f.data));
          continue;
        }
        if (f.id == 'COMM') {
          final c = langTextOf(f);
          // Основной комментарий заменён значением из редактора.
          if (firstComm && c != null && (c.$1.isEmpty || !_isMachineComment(c.$1))) {
            firstComm = false;
            continue;
          }
        }
        if (f.id == 'USLT' && firstUslt) {
          firstUslt = false;
          continue;
        }
        out.add((f.id, f.data));
      }
    }

    final nc = u.newCover;
    if (nc != null) {
      out.add(('APIC', (BytesBuilder()
            ..addByte(0)
            ..add(nc.mime.codeUnits)
            ..add([0, 3, 0]) // терминатор mime, тип «передняя обложка», пустое описание
            ..add(nc.data))
          .toBytes()));
    }

    final body = BytesBuilder();
    for (final (id, data) in out) {
      if (id.length != 4) continue;
      body
        ..add(id.codeUnits)
        ..add([data.length >> 24 & 0xFF, data.length >> 16 & 0xFF, data.length >> 8 & 0xFF, data.length & 0xFF])
        ..add([0, 0])
        ..add(data);
    }
    const padding = 2048;
    final size = body.length + padding;
    final res = BytesBuilder(copy: false)
      ..add([0x49, 0x44, 0x33, 3, 0, 0])
      ..add([size >> 21 & 0x7f, size >> 14 & 0x7f, size >> 7 & 0x7f, size & 0x7f])
      ..add(body.takeBytes())
      ..add(Uint8List(padding))
      ..add(Uint8List.sublistView(file, audioStart, audioEnd));
    return res.toBytes();
  }

  static const v1Genres = [
    'Blues', 'Classic Rock', 'Country', 'Dance', 'Disco', 'Funk', 'Grunge', 'Hip-Hop',
    'Jazz', 'Metal', 'New Age', 'Oldies', 'Other', 'Pop', 'R&B', 'Rap', 'Reggae', 'Rock',
    'Techno', 'Industrial', 'Alternative', 'Ska', 'Death Metal', 'Pranks', 'Soundtrack',
    'Euro-Techno', 'Ambient', 'Trip-Hop', 'Vocal', 'Jazz+Funk', 'Fusion', 'Trance',
    'Classical', 'Instrumental', 'Acid', 'House', 'Game', 'Sound Clip', 'Gospel', 'Noise',
    'AlternRock', 'Bass', 'Soul', 'Punk', 'Space', 'Meditative', 'Instrumental Pop',
    'Instrumental Rock', 'Ethnic', 'Gothic', 'Darkwave', 'Techno-Industrial', 'Electronic',
    'Pop-Folk', 'Eurodance', 'Dream', 'Southern Rock', 'Comedy', 'Cult', 'Gangsta', 'Top 40',
    'Christian Rap', 'Pop/Funk', 'Jungle', 'Native American', 'Cabaret', 'New Wave',
    'Psychadelic', 'Rave', 'Showtunes', 'Trailer', 'Lo-Fi', 'Tribal', 'Acid Punk',
    'Acid Jazz', 'Polka', 'Retro', 'Musical', 'Rock & Roll', 'Hard Rock',
  ];
}
