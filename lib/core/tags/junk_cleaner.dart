import 'package:path/path.dart' as p;

import 'track_tags.dart';

class FieldChange {
  final String field;
  final String? before;
  final String? after;
  const FieldChange(this.field, this.before, this.after);
}

class CleanupResult {
  final TrackTags tags;
  final List<FieldChange> changes;

  /// Ключи [ExtraField], которые выглядят как реклама/ссылки.
  final Set<String> junkExtras;
  const CleanupResult(this.tags, this.changes, this.junkExtras);

  bool get isEmpty => changes.isEmpty && junkExtras.isEmpty;
}

/// Вычищает из тегов «рекламу»: адреса сайтов, «скачано с …», «(Official Audio)»,
/// подчёркивания вместо пробелов и прочий мусор скачанных файлов.
class JunkCleaner {
  static const _tlds = 'ru|su|com|net|org|info|biz|fm|cc|io|tv|club|pro|online|site|'
      'xyz|top|mobi|ws|uk|ua|by|kz|eu|co\\.uk|org\\.ru|com\\.ua|space|website|vip';

  static final _url = RegExp(r'(?:https?://|www\.)\S+', caseSensitive: false);
  static final _domain =
      RegExp('(?<![\\w@])[a-z0-9][a-z0-9-]*(?:\\.[a-z0-9-]+)*\\.(?:$_tlds)(?![\\w.])(?:/\\S*)?', caseSensitive: false);

  static const _junkWords = [
    'скачан', 'скачать', 'скачивай', 'музыка на', 'бесплатно', 'слушать онлайн',
    'download', 'free mp3', 'mp3 free', 'downloaded', 'ripped by', 'uploaded by',
    'promo only', 'zaycev', 'muzofond', 'hitmo', 'mp3party', 'muzmo', 'drivemusic',
    'mp3-tut', 'patefon', 'lightaudio', 'xn--', 'vk.com', 'vk com', 'telegram', 't.me',
  ];

  static final _bracketJunk = RegExp(
    r'\s*[\[\(\{]\s*(?:official\s+)?(?:music\s+)?(?:audio|video|visualizer|lyrics?|lyric\s+video|'
    r'hq|hd|4k|320\s*kbps|\d{3}\s*kbps|mp3|free\s+download|clip|клип|премьера(?:\s+клипа)?|'
    r'премьера\s+трека|official|официальн\w*(?:\s+\w+)?)\s*[\]\)\}]',
    caseSensitive: false,
  );

  static bool _hasJunk(String s) {
    final l = s.toLowerCase();
    return _url.hasMatch(s) || _domain.hasMatch(s) || _junkWords.any(l.contains);
  }

  /// Чистит одно текстовое значение (название, исполнитель, альбом...).
  static String cleanValue(String s) {
    var r = s;
    // Скобки, внутри которых сайт или «скачано с ...», — целиком.
    r = r.replaceAllMapped(RegExp(r'\s*[\[\(\{\|]([^\]\)\}\|]*)[\]\)\}\|]'), (m) {
      return _hasJunk(m.group(1)!) ? '' : m.group(0)!;
    });
    r = r.replaceAll(_bracketJunk, '');
    // Хвосты вида « - zaycev.net», « | muzofond.fm», «скачано с ...».
    r = r.replaceAll(
        RegExp(r'\s*(?:скачано|скачан|скачать|downloaded|download|uploaded)\s+(?:с|from|бесплатно\s+на|на|at|by)?\s*.*$',
            caseSensitive: false),
        '');
    r = r.replaceAll(_url, '');
    r = r.replaceAll(_domain, '');
    // Подчёркивания вместо пробелов.
    if (!r.contains(' ') && r.contains('_')) r = r.replaceAll('_', ' ');
    r = r.replaceAll(RegExp(r'\(\s*\)|\[\s*\]|\{\s*\}'), '');
    r = r.replaceAll(RegExp(r'\s{2,}'), ' ');
    // Висящие разделители по краям.
    r = r.replaceAll(RegExp(r'^[\s\-–—|•:_.,~/]+|[\s\-–—|•:_,~/]+$'), '');
    return r.trim();
  }

  /// Пытается достать «Исполнитель - Название» из имени файла.
  static (String?, String?) fromFileName(String path) {
    var name = p.basenameWithoutExtension(path);
    name = cleanValue(name);
    name = name.replaceFirst(RegExp(r'^\d{1,3}\s*[-._)]\s*'), ''); // «01. », «02 - »
    final m = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(name);
    if (m != null) return (m.group(1)!.trim(), m.group(2)!.trim());
    return (null, name.isEmpty ? null : name);
  }

  static CleanupResult clean(TrackTags t, {String? path}) {
    final changes = <FieldChange>[];
    String? fix(String label, String? v) {
      if (v == null) return null;
      final c = cleanValue(v);
      final out = c.isEmpty ? null : c;
      if (out != v) changes.add(FieldChange(label, v, out));
      return out;
    }

    var title = fix('Название', t.title);
    var artist = fix('Исполнитель', t.artist);
    final album = fix('Альбом', t.album);
    final albumArtist = fix('Исполнитель альбома', t.albumArtist);
    final genre = fix('Жанр', t.genre);
    final grouping = fix('Отображаемое название', t.grouping);

    // Комментарий с рекламой обычно бесполезен целиком.
    String? comment = t.comment;
    if (comment != null && _hasJunk(comment)) {
      changes.add(FieldChange('Комментарий', comment, null));
      comment = null;
    }

    // «Исполнитель - Название» в поле названия при пустом исполнителе.
    if ((artist == null || artist.isEmpty) && title != null) {
      final m = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(title);
      if (m != null) {
        changes.add(FieldChange('Исполнитель', artist, m.group(1)!.trim()));
        changes.add(FieldChange('Название', title, m.group(2)!.trim()));
        artist = m.group(1)!.trim();
        title = m.group(2)!.trim();
      }
    }

    // Пустые теги — заполняем из имени файла.
    if (path != null && (title == null || artist == null)) {
      final (fa, ft) = fromFileName(path);
      if (title == null && ft != null) {
        changes.add(FieldChange('Название', null, ft));
        title = ft;
      }
      if (artist == null && fa != null) {
        changes.add(FieldChange('Исполнитель', null, fa));
        artist = fa;
      }
    }

    final junkExtras = <String>{
      for (final e in t.extras)
        if (_hasJunk(e.value) ||
            e.key.startsWith('W') ||
            e.key.startsWith('ID3V1') ||
            e.label == 'Кем закодировано' ||
            e.key.startsWith('PRIV'))
          e.key,
    };

    final tags = TrackTags(
      title: title,
      grouping: grouping,
      artist: artist,
      album: album,
      albumArtist: albumArtist,
      genre: genre,
      year: t.year,
      trackNumber: t.trackNumber,
      discNumber: t.discNumber,
      comment: comment,
      lyrics: t.lyrics,
      hasCover: t.hasCover,
      extras: t.extras,
    );
    return CleanupResult(tags, changes, junkExtras);
  }
}
