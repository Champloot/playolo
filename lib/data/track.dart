import 'package:path/path.dart' as p;

import '../core/tags/track_tags.dart';

/// Трек библиотеки: путь к файлу + кэшированные теги.
class Track {
  final String path;
  final int size;
  final int modified;
  final TrackTags tags;

  Track({required this.path, required this.size, required this.modified, required this.tags});

  String get fileName => p.basename(path);
  String get folder => p.dirname(path);

  String get title => tags.title ?? p.basenameWithoutExtension(path);

  /// То, что показывается крупно: «Группа», если заполнена, иначе название.
  String get displayTitle => tags.grouping ?? title;
  String get artist => tags.artist ?? 'Неизвестный исполнитель';
  String get album => tags.album ?? 'Без альбома';
  String get albumArtist => tags.albumArtist ?? artist;
  String get albumKey => '$albumArtist\u0000$album';

  String get subtitle {
    // С «Группой» официальное название уходит во вторую строку.
    final parts = [if (tags.grouping != null) title, tags.artist, if (tags.grouping == null) tags.album]
        .whereType<String>();
    return parts.isEmpty ? fileName : parts.join(' • ');
  }

  /// Строка для поиска: все теги + имя файла, в нижнем регистре, ё→е.
  late final String haystack = normalize([
    tags.title,
    tags.grouping,
    tags.artist,
    tags.album,
    tags.albumArtist,
    tags.genre,
    tags.year,
    fileName,
  ].whereType<String>().join(' '));

  static String normalize(String s) => s.toLowerCase().replaceAll('ё', 'е');

  Track withTags(TrackTags t, {int? size, int? modified}) =>
      Track(path: path, size: size ?? this.size, modified: modified ?? this.modified, tags: t);

  Map<String, dynamic> toJson() => {'p': path, 's': size, 'm': modified, 't': tags.toJson()};

  factory Track.fromJson(Map<String, dynamic> j) => Track(
        path: j['p'] as String,
        size: j['s'] as int,
        modified: j['m'] as int,
        tags: TrackTags.fromJson((j['t'] as Map).cast<String, dynamic>()),
      );

  static int compareInAlbum(Track a, Track b) {
    final d = (a.tags.discNo ?? 1).compareTo(b.tags.discNo ?? 1);
    if (d != 0) return d;
    final t = (a.tags.trackNo ?? 9999).compareTo(b.tags.trackNo ?? 9999);
    if (t != 0) return t;
    return a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase());
  }
}
