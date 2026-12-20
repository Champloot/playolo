import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'id3.dart';
import 'track_tags.dart';

class _Atom {
  final String type;

  /// Смещение начала атома (заголовка) в буфере.
  final int start;

  /// Смещение начала содержимого (после заголовка).
  final int body;
  final int end;
  _Atom(this.type, this.start, this.body, this.end);
}

/// Теги iTunes в MP4/M4A (moov/udta/meta/ilst).
///
/// При записи пересобирается только `moov`. Если `moov` лежит перед `mdat`
/// (faststart), смещения чанков в `stco`/`co64` сдвигаются на разницу размеров.
class Mp4 {
  static const _containers = {'moov', 'trak', 'mdia', 'minf', 'stbl', 'udta', 'edts', 'dinf'};

  static const _labels = {
    '©too': 'Кодировщик', '©enc': 'Кем закодировано', '©wrt': 'Композитор',
    'cprt': 'Copyright', 'desc': 'Описание', 'ldes': 'Описание',
    'tmpo': 'BPM', 'cpil': 'Сборник', 'pgap': 'Без паузы', 'rtng': 'Рейтинг',
    'soar': 'Сортировка исполнителя', 'sonm': 'Сортировка названия', 'soal': 'Сортировка альбома',
    'purd': 'Дата покупки', 'apID': 'Аккаунт', 'stik': 'Тип медиа',
  };

  static const _managed = {'©nam', '©grp', '©ART', '©alb', 'aART', '©gen', 'gnre', '©day', 'trkn', 'disk', '©cmt', '©lyr'};

  static String _type(List<int> b, int o) => latin1.decode(b.sublist(o, o + 4));
  static Uint8List _typeBytes(String t) => Uint8List.fromList(latin1.encode(t));

  static int _be32(List<int> b, int o) => b[o] << 24 | b[o + 1] << 16 | b[o + 2] << 8 | b[o + 3];

  static List<_Atom> _children(Uint8List b, int from, int to) {
    final out = <_Atom>[];
    var p = from;
    while (p + 8 <= to) {
      var size = _be32(b, p);
      final type = _type(b, p + 4);
      var hdr = 8;
      if (size == 1) {
        if (p + 16 > to) break;
        size = ByteData.sublistView(b, p + 8, p + 16).getUint64(0);
        hdr = 16;
      } else if (size == 0) {
        size = to - p;
      }
      if (size < hdr || p + size > to) break;
      out.add(_Atom(type, p, p + hdr, p + size));
      p += size;
    }
    return out;
  }

  static _Atom? _child(Uint8List b, _Atom parent, String type, {int skip = 0}) {
    for (final a in _children(b, parent.body + skip, parent.end)) {
      if (a.type == type) return a;
    }
    return null;
  }

  /// Смещение детей внутри `meta`: у iTunes это full box (+4 байта версии/флагов),
  /// у QuickTime — обычный контейнер.
  static int _metaSkip(Uint8List b, _Atom meta) {
    if (meta.body + 8 <= meta.end) {
      final t = _type(b, meta.body + 4);
      if (t == 'hdlr' || t == 'ilst') return 0;
    }
    return 4;
  }

  static _Atom? _ilst(Uint8List moovBuf, _Atom moov) {
    final udta = _child(moovBuf, moov, 'udta');
    final meta = udta == null ? _child(moovBuf, moov, 'meta') : _child(moovBuf, udta, 'meta');
    if (meta == null) return null;
    return _child(moovBuf, meta, 'ilst', skip: _metaSkip(moovBuf, meta));
  }

  /// (тип данных, данные) первого `data` атома элемента.
  static (int, Uint8List)? _data(Uint8List b, _Atom item) {
    for (final a in _children(b, item.body, item.end)) {
      if (a.type == 'data' && a.end - a.body >= 8) {
        final kind = _be32(b, a.body) & 0xFFFFFF;
        return (kind, Uint8List.sublistView(b, a.body + 8, a.end));
      }
    }
    return null;
  }

  static String? _freeformName(Uint8List b, _Atom item) {
    for (final a in _children(b, item.body, item.end)) {
      if (a.type == 'name' && a.end - a.body > 4) {
        return utf8.decode(b.sublist(a.body + 4, a.end), allowMalformed: true);
      }
    }
    return null;
  }

  static TrackTags _tags(Uint8List b, _Atom? ilst) {
    if (ilst == null) return TrackTags.empty;
    final items = _children(b, ilst.body, ilst.end);
    final m = <String, String>{};
    final extras = <ExtraField>[];
    var hasCover = false;
    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      final key = '${it.type}#$i';
      final d = _data(b, it);
      if (it.type == 'covr') {
        hasCover = d != null;
        continue;
      }
      if (d == null) continue;
      final (kind, data) = d;
      switch (it.type) {
        case 'trkn' || 'disk':
          if (data.length >= 6) {
            final n = data[2] << 8 | data[3];
            final total = data[4] << 8 | data[5];
            if (n > 0) m[it.type] = total > 0 ? '$n/$total' : '$n';
          }
        case 'gnre':
          if (data.length >= 2) {
            final g = (data[0] << 8 | data[1]) - 1;
            if (g >= 0 && g < Id3.v1Genres.length) m['gnre'] = Id3.v1Genres[g];
          }
        default:
          final text = kind == 1 ? utf8.decode(data, allowMalformed: true).trim() : null;
          if (_managed.contains(it.type)) {
            if (text != null && text.isNotEmpty) m[it.type] = text;
          } else if (it.type == '----') {
            final name = _freeformName(b, it) ?? '----';
            extras.add(ExtraField(key, name, text ?? '(${data.length} байт)'));
          } else {
            extras.add(ExtraField(key, _labels[it.type] ?? it.type,
                text ?? (data.length <= 4 ? data.fold<int>(0, (a, x) => a << 8 | x).toString() : '(${data.length} байт)')));
          }
      }
    }
    var year = m['©day'];
    if (year != null && year.length > 4 && RegExp(r'^\d{4}').hasMatch(year)) year = year.substring(0, 4);
    return TrackTags(
      title: m['©nam'],
      grouping: m['©grp'],
      artist: m['©ART'],
      album: m['©alb'],
      albumArtist: m['aART'],
      genre: m['©gen'] ?? m['gnre'],
      year: year,
      trackNumber: m['trkn'],
      discNumber: m['disk'],
      comment: m['©cmt'],
      lyrics: m['©lyr']?.replaceAll('\r\n', '\n').replaceAll('\r', '\n'),
      hasCover: hasCover,
      extras: extras,
    );
  }

  /// Находит moov в файле, читая только заголовки атомов.
  static Uint8List? _readMoov(RandomAccessFile f) {
    final len = f.lengthSync();
    var p = 0;
    while (p + 8 <= len) {
      f.setPositionSync(p);
      final h = f.readSync(16);
      if (h.length < 8) break;
      var size = _be32(h, 0);
      final type = _type(h, 4);
      if (size == 1 && h.length >= 16) size = ByteData.sublistView(h, 8, 16).getUint64(0);
      if (size == 0) size = len - p;
      if (size < 8) break;
      if (type == 'moov') {
        f.setPositionSync(p);
        return f.readSync(size);
      }
      p += size;
    }
    return null;
  }

  static TrackTags readFile(RandomAccessFile f) {
    final moov = _readMoov(f);
    if (moov == null) return TrackTags.empty;
    final atom = _children(moov, 0, moov.length).first;
    return _tags(moov, _ilst(moov, atom));
  }

  static TrackTags parseTags(Uint8List file) {
    final moov = _children(file, 0, file.length).where((a) => a.type == 'moov').firstOrNull;
    return moov == null ? TrackTags.empty : _tags(file, _ilst(file, moov));
  }

  static CoverArt? readCoverFile(RandomAccessFile f) {
    final moov = _readMoov(f);
    if (moov == null) return null;
    final ilst = _ilst(moov, _children(moov, 0, moov.length).first);
    if (ilst == null) return null;
    for (final it in _children(moov, ilst.body, ilst.end)) {
      if (it.type != 'covr') continue;
      final d = _data(moov, it);
      if (d == null) return null;
      return CoverArt(d.$1 == 14 ? 'image/png' : 'image/jpeg', Uint8List.fromList(d.$2));
    }
    return null;
  }

  // ----------------------------------------------------------------- запись

  static Uint8List _box(String type, List<int> body) {
    final b = BytesBuilder(copy: false);
    final size = body.length + 8;
    b.add([size >> 24 & 255, size >> 16 & 255, size >> 8 & 255, size & 255]);
    b.add(_typeBytes(type));
    b.add(body);
    return b.toBytes();
  }

  static Uint8List _dataItem(String type, int kind, List<int> payload) =>
      _box(type, _box('data', [0, 0, 0, kind, 0, 0, 0, 0, ...payload]));

  static Uint8List _pair(String type, String? v, int len) {
    final parts = v!.split('/');
    final n = int.tryParse(parts[0].trim()) ?? 0;
    final total = parts.length > 1 ? int.tryParse(parts[1].trim()) ?? 0 : 0;
    final payload = [0, 0, n >> 8 & 255, n & 255, total >> 8 & 255, total & 255, if (len == 8) ...[0, 0]];
    return _dataItem(type, 0, payload);
  }

  static Uint8List rebuild(Uint8List file, TagUpdate u) {
    final top = _children(file, 0, file.length);
    final moov = top.where((a) => a.type == 'moov').firstOrNull;
    if (moov == null) throw const FormatException('Нет атома moov');
    if (top.any((a) => a.type == 'moof')) {
      throw UnsupportedError('Фрагментированный MP4 пока не поддерживается');
    }

    // --- новый ilst
    final ilst = BytesBuilder(copy: false);
    final t = u.tags;
    void text(String type, String? v) {
      if (v != null && v.trim().isNotEmpty) ilst.add(_dataItem(type, 1, utf8.encode(v.trim())));
    }

    text('©nam', t.title);
    text('©grp', t.grouping);
    text('©ART', t.artist);
    text('©alb', t.album);
    text('aART', t.albumArtist);
    text('©gen', t.genre);
    text('©day', t.year);
    if (t.trackNumber != null && t.trackNumber!.trim().isNotEmpty) ilst.add(_pair('trkn', t.trackNumber, 8));
    if (t.discNumber != null && t.discNumber!.trim().isNotEmpty) ilst.add(_pair('disk', t.discNumber, 6));
    text('©cmt', t.comment);
    text('©lyr', t.lyrics);

    final oldIlst = _ilst(file, moov);
    if (oldIlst != null) {
      final items = _children(file, oldIlst.body, oldIlst.end);
      for (var i = 0; i < items.length; i++) {
        final it = items[i];
        if (_managed.contains(it.type)) continue;
        if (it.type == 'covr' && u.dropOldCover) continue;
        if (u.removeExtras.contains('${it.type}#$i')) continue;
        ilst.add(Uint8List.sublistView(file, it.start, it.end));
      }
    }
    final nc = u.newCover;
    if (nc != null) ilst.add(_dataItem('covr', nc.mime.contains('png') ? 14 : 13, nc.data));
    final newIlst = _box('ilst', ilst.takeBytes());

    // --- новый meta (hdlr сохраняем, если был)
    final udta = _child(file, moov, 'udta');
    final oldMeta = udta == null ? null : _child(file, udta, 'meta');
    final meta = BytesBuilder(copy: false)..add([0, 0, 0, 0]);
    Uint8List? hdlr;
    if (oldMeta != null) {
      final skip = _metaSkip(file, oldMeta);
      for (final c in _children(file, oldMeta.body + skip, oldMeta.end)) {
        if (c.type == 'hdlr') hdlr = Uint8List.sublistView(file, c.start, c.end);
      }
      for (final c in _children(file, oldMeta.body + skip, oldMeta.end)) {
        if (c.type == 'hdlr' || c.type == 'ilst' || c.type == 'free') continue;
        meta.add(Uint8List.sublistView(file, c.start, c.end));
      }
    }
    hdlr ??= _box('hdlr', [0, 0, 0, 0, 0, 0, 0, 0, ...'mdirappl'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
    final metaBody = BytesBuilder(copy: false)
      ..add([0, 0, 0, 0])
      ..add(hdlr)
      ..add(newIlst)
      ..add(meta.takeBytes().sublist(4));
    final newMeta = _box('meta', metaBody.takeBytes());

    // --- новый udta
    final udtaBody = BytesBuilder(copy: false);
    if (udta != null) {
      for (final c in _children(file, udta.body, udta.end)) {
        if (c.type == 'meta') continue;
        udtaBody.add(Uint8List.sublistView(file, c.start, c.end));
      }
    }
    udtaBody.add(newMeta);
    final newUdta = _box('udta', udtaBody.takeBytes());

    // --- новый moov: всё, кроме udta, + новый udta в конце
    final moovParts = <Uint8List>[];
    for (final c in _children(file, moov.body, moov.end)) {
      if (c.type == 'udta') continue;
      moovParts.add(Uint8List.fromList(file.sublist(c.start, c.end)));
    }
    moovParts.add(newUdta);
    final moovBody = BytesBuilder(copy: false);
    for (final part in moovParts) {
      moovBody.add(part);
    }
    final newMoov = _box('moov', moovBody.takeBytes());

    // --- если moov перед mdat, сдвигаем смещения чанков
    final delta = newMoov.length - (moov.end - moov.start);
    final mdatAfter = top.any((a) => a.type == 'mdat' && a.start > moov.start);
    if (delta != 0 && mdatAfter) {
      _shiftOffsets(newMoov, 0, newMoov.length, moov.start, delta);
    }

    final out = BytesBuilder(copy: false);
    for (final a in top) {
      if (a.type == 'moov') {
        out.add(newMoov);
      } else {
        out.add(Uint8List.sublistView(file, a.start, a.end));
      }
    }
    return out.toBytes();
  }

  /// Рекурсивно правит stco/co64: смещения, указывающие за [after], сдвигаются на [delta].
  static void _shiftOffsets(Uint8List b, int from, int to, int after, int delta) {
    final bd = ByteData.sublistView(b);
    for (final a in _children(b, from, to)) {
      if (a.type == 'moov' || _containers.contains(a.type)) {
        _shiftOffsets(b, a.body, a.end, after, delta);
      } else if (a.type == 'stco') {
        final n = bd.getUint32(a.body + 4);
        for (var i = 0; i < n; i++) {
          final o = a.body + 8 + i * 4;
          final v = bd.getUint32(o);
          if (v > after) bd.setUint32(o, v + delta);
        }
      } else if (a.type == 'co64') {
        final n = bd.getUint32(a.body + 4);
        for (var i = 0; i < n; i++) {
          final o = a.body + 8 + i * 8;
          final v = bd.getUint64(o);
          if (v > after) bd.setUint64(o, v + delta);
        }
      }
    }
  }
}
