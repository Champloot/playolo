import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'track_tags.dart';

class _Block {
  final int type;
  final Uint8List data;
  _Block(this.type, this.data);
}

class _FlacParsed {
  final List<_Block> blocks;

  /// Смещение маркера `fLaC` (бывает, что перед ним лежит ID3v2).
  final int start;
  final int audioStart;
  _FlacParsed(this.blocks, this.start, this.audioStart);
}

/// Vorbis comments во FLAC: чтение и запись.
class Flac {
  static const _vorbisComment = 4;
  static const _padding = 1;
  static const _picture = 6;

  static const _fieldKeys = {
    'TITLE', 'GROUPING', 'ARTIST', 'ALBUM', 'ALBUMARTIST', 'ALBUM ARTIST', 'GENRE', 'DATE', 'YEAR',
    'TRACKNUMBER', 'TRACKTOTAL', 'TOTALTRACKS', 'DISCNUMBER', 'DISCTOTAL', 'TOTALDISCS',
    'COMMENT', 'DESCRIPTION', 'LYRICS', 'UNSYNCEDLYRICS',
  };

  static int _skipId3(Uint8List b) {
    if (b.length >= 10 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) {
      final size = (b[6] & 0x7f) << 21 | (b[7] & 0x7f) << 14 | (b[8] & 0x7f) << 7 | (b[9] & 0x7f);
      return 10 + size + ((b[5] & 0x10) != 0 ? 10 : 0);
    }
    return 0;
  }

  static bool _isMarker(Uint8List b, int p) =>
      p + 4 <= b.length && b[p] == 0x66 && b[p + 1] == 0x4C && b[p + 2] == 0x61 && b[p + 3] == 0x43;

  static _FlacParsed? _parse(Uint8List b, {bool skipPictureData = false}) {
    final start = _skipId3(b);
    if (!_isMarker(b, start)) return null;
    var p = start + 4;
    final blocks = <_Block>[];
    while (p + 4 <= b.length) {
      final h = b[p];
      final last = h & 0x80 != 0;
      final type = h & 0x7f;
      final len = b[p + 1] << 16 | b[p + 2] << 8 | b[p + 3];
      p += 4;
      if (p + len > b.length) {
        if (skipPictureData && type == _picture) {
          blocks.add(_Block(type, Uint8List(0)));
          p += len;
          if (last) break;
          continue;
        }
        return null;
      }
      blocks.add(_Block(type, Uint8List.sublistView(b, p, p + len)));
      p += len;
      if (last) break;
    }
    return _FlacParsed(blocks, start, p);
  }

  static List<(String, String)> _comments(Uint8List d) {
    final bd = ByteData.sublistView(d);
    var p = 0;
    final vendorLen = bd.getUint32(p, Endian.little);
    p += 4 + vendorLen;
    final n = bd.getUint32(p, Endian.little);
    p += 4;
    final out = <(String, String)>[];
    for (var i = 0; i < n && p + 4 <= d.length; i++) {
      final l = bd.getUint32(p, Endian.little);
      p += 4;
      if (p + l > d.length) break;
      final s = utf8.decode(d.sublist(p, p + l), allowMalformed: true);
      p += l;
      final eq = s.indexOf('=');
      if (eq <= 0) continue;
      out.add((s.substring(0, eq).toUpperCase(), s.substring(eq + 1)));
    }
    return out;
  }

  static String _vendor(Uint8List d) {
    final l = ByteData.sublistView(d).getUint32(0, Endian.little);
    return utf8.decode(d.sublist(4, 4 + l), allowMalformed: true);
  }

  static TrackTags _tagsFrom(_FlacParsed p) {
    final m = <String, String>{};
    final extras = <ExtraField>[];
    var hasCover = false;
    for (final b in p.blocks) {
      if (b.type == _picture) hasCover = true;
      if (b.type != _vorbisComment) continue;
      final cs = _comments(b.data);
      for (var i = 0; i < cs.length; i++) {
        final (k, v) = cs[i];
        if (_fieldKeys.contains(k)) {
          m[k] = m.containsKey(k) ? '${m[k]}; $v' : v;
        } else if (k != 'METADATA_BLOCK_PICTURE') {
          extras.add(ExtraField('$k#$i', k, v));
        }
      }
    }
    String? join(String? a, String? total) {
      if (a == null || a.isEmpty) return null;
      return (total == null || a.contains('/')) ? a : '$a/$total';
    }

    String? date = m['DATE'] ?? m['YEAR'];
    if (date != null && date.length > 4 && RegExp(r'^\d{4}').hasMatch(date)) {
      date = date.substring(0, 4);
    }
    return TrackTags(
      title: m['TITLE'],
      grouping: m['GROUPING'],
      artist: m['ARTIST'],
      album: m['ALBUM'],
      albumArtist: m['ALBUMARTIST'] ?? m['ALBUM ARTIST'],
      genre: m['GENRE'],
      year: date,
      trackNumber: join(m['TRACKNUMBER'], m['TRACKTOTAL'] ?? m['TOTALTRACKS']),
      discNumber: join(m['DISCNUMBER'], m['DISCTOTAL'] ?? m['TOTALDISCS']),
      comment: m['COMMENT'] ?? m['DESCRIPTION'],
      lyrics: m['LYRICS'] ?? m['UNSYNCEDLYRICS'],
      hasCover: hasCover,
      extras: extras,
    );
  }

  static TrackTags parseTags(Uint8List bytes) {
    final p = _parse(bytes);
    return p == null ? TrackTags.empty : _tagsFrom(p);
  }

  /// Чтение для сканера: блоки метаданных без аудио и без тела картинок.
  static TrackTags readFile(RandomAccessFile f) {
    final len = f.lengthSync();
    f.setPositionSync(0);
    final head = f.readSync(10);
    var start = _skipId3(head);
    final b = BytesBuilder(copy: false);
    f.setPositionSync(start);
    if (!_isMarker(f.readSync(4), 0)) return TrackTags.empty;
    var pos = start + 4;
    var hasCover = false;
    while (pos + 4 <= len) {
      f.setPositionSync(pos);
      final h = f.readSync(4);
      final last = h[0] & 0x80 != 0;
      final type = h[0] & 0x7f;
      final l = h[1] << 16 | h[2] << 8 | h[3];
      if (type == _vorbisComment) b.add(f.readSync(l));
      if (type == _picture) hasCover = true;
      pos += 4 + l;
      if (last) break;
    }
    final data = b.takeBytes();
    if (data.isEmpty) return TrackTags(hasCover: hasCover);
    final fake = _FlacParsed([_Block(_vorbisComment, data)], 0, 0);
    return _tagsFrom(fake).copyWith(hasCover: hasCover);
  }

  static CoverArt? readCover(Uint8List bytes) {
    final p = _parse(bytes);
    if (p == null) return null;
    CoverArt? any;
    for (final b in p.blocks.where((b) => b.type == _picture)) {
      final bd = ByteData.sublistView(b.data);
      var o = 0;
      final type = bd.getUint32(o);
      o += 4;
      final ml = bd.getUint32(o);
      o += 4;
      final mime = String.fromCharCodes(b.data.sublist(o, o + ml));
      o += ml;
      final dl = bd.getUint32(o);
      o += 4 + dl + 16;
      final len = bd.getUint32(o);
      o += 4;
      final c = CoverArt(mime, Uint8List.sublistView(b.data, o, o + len));
      if (type == 3) return c;
      any ??= c;
    }
    return any;
  }

  static Uint8List rebuild(Uint8List file, TagUpdate u) {
    final p = _parse(file);
    if (p == null) throw const FormatException('Не FLAC');
    var vendor = 'playolo';
    final keep = <(String, String)>[];
    for (final b in p.blocks.where((b) => b.type == _vorbisComment)) {
      vendor = _vendor(b.data);
      final cs = _comments(b.data);
      for (var i = 0; i < cs.length; i++) {
        final (k, v) = cs[i];
        if (_fieldKeys.contains(k)) continue;
        if (u.removeExtras.contains('$k#$i')) continue;
        if (k == 'METADATA_BLOCK_PICTURE' && u.dropOldCover) continue;
        keep.add((k, v));
      }
    }
    final t = u.tags;
    final fields = <(String, String)>[];
    void add(String k, String? v) {
      if (v != null && v.trim().isNotEmpty) fields.add((k, v.trim()));
    }

    add('TITLE', t.title);
    add('GROUPING', t.grouping);
    add('ARTIST', t.artist);
    add('ALBUM', t.album);
    add('ALBUMARTIST', t.albumArtist);
    add('GENRE', t.genre);
    add('DATE', t.year);
    void numPair(String key, String totalKey, String? v) {
      if (v == null || v.trim().isEmpty) return;
      final parts = v.split('/');
      add(key, parts[0]);
      if (parts.length > 1) add(totalKey, parts[1]);
    }

    numPair('TRACKNUMBER', 'TRACKTOTAL', t.trackNumber);
    numPair('DISCNUMBER', 'DISCTOTAL', t.discNumber);
    add('COMMENT', t.comment);
    add('LYRICS', t.lyrics);
    fields.addAll(keep);

    final vc = BytesBuilder();
    void le32(int v) => vc.add([v & 0xFF, v >> 8 & 0xFF, v >> 16 & 0xFF, v >> 24 & 0xFF]);
    final vb = utf8.encode(vendor);
    le32(vb.length);
    vc.add(vb);
    le32(fields.length);
    for (final (k, v) in fields) {
      final e = utf8.encode('$k=$v');
      le32(e.length);
      vc.add(e);
    }

    final blocks = <_Block>[];
    for (final b in p.blocks) {
      if (b.type == _vorbisComment || b.type == _padding) continue;
      if (b.type == _picture && u.dropOldCover) continue;
      blocks.add(b);
    }
    // STREAMINFO обязан быть первым; комментарии — сразу за ним.
    blocks.insert(blocks.isEmpty ? 0 : 1, _Block(_vorbisComment, vc.toBytes()));
    final nc = u.newCover;
    if (nc != null) {
      final pic = BytesBuilder();
      void be32(int v) => pic.add([v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255]);
      be32(3); // передняя обложка
      be32(nc.mime.length);
      pic.add(nc.mime.codeUnits);
      be32(0); // описание
      be32(0); be32(0); be32(0); be32(0); // ширина, высота, глубина, цвета — 0 = неизвестно
      be32(nc.data.length);
      pic.add(nc.data);
      blocks.insert(2.clamp(0, blocks.length), _Block(_picture, pic.toBytes()));
    }
    blocks.add(_Block(_padding, Uint8List(4096)));

    final out = BytesBuilder(copy: false)..add('fLaC'.codeUnits);
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      final last = i == blocks.length - 1;
      out.add([(last ? 0x80 : 0) | b.type, b.data.length >> 16 & 0xFF, b.data.length >> 8 & 0xFF, b.data.length & 0xFF]);
      out.add(b.data);
    }
    out.add(Uint8List.sublistView(file, p.audioStart));
    return out.toBytes();
  }
}
