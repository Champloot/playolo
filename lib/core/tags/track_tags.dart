import 'dart:typed_data';

/// Поле, которое плеер не редактирует как отдельное (URL, «encoded by»,
/// пользовательские TXXX и т.п.), но показывает и позволяет удалить.
class ExtraField {
  /// Уникальный ключ внутри файла, например `WXXX#0` или `ENCODER#1`.
  final String key;

  /// Человекочитаемое имя поля.
  final String label;
  final String value;

  const ExtraField(this.key, this.label, this.value);
}

/// Обложка, встроенная в файл.
class CoverArt {
  final String mime;
  final Uint8List data;
  const CoverArt(this.mime, this.data);
}

/// Нормализованный набор тегов, общий для MP3 (ID3) и FLAC (Vorbis comments).
class TrackTags {
  final String? title;

  /// «Группа» (TIT1 / ©grp / GROUPING): подпись вроде «Bleach — Opening 2».
  /// Если заполнена, в списках показывается вместо названия.
  final String? grouping;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final String? year;
  final String? trackNumber;
  final String? discNumber;
  final String? comment;
  final String? lyrics;
  final bool hasCover;
  final List<ExtraField> extras;

  const TrackTags({
    this.title,
    this.grouping,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.year,
    this.trackNumber,
    this.discNumber,
    this.comment,
    this.lyrics,
    this.hasCover = false,
    this.extras = const [],
  });

  static const empty = TrackTags();

  /// Значение `''` в [copyWith] означает «очистить поле».
  TrackTags copyWith({
    String? title,
    String? grouping,
    String? artist,
    String? album,
    String? albumArtist,
    String? genre,
    String? year,
    String? trackNumber,
    String? discNumber,
    String? comment,
    String? lyrics,
    bool? hasCover,
    List<ExtraField>? extras,
  }) {
    String? pick(String? next, String? old) =>
        next == null ? old : (next.trim().isEmpty ? null : next);
    return TrackTags(
      title: pick(title, this.title),
      grouping: pick(grouping, this.grouping),
      artist: pick(artist, this.artist),
      album: pick(album, this.album),
      albumArtist: pick(albumArtist, this.albumArtist),
      genre: pick(genre, this.genre),
      year: pick(year, this.year),
      trackNumber: pick(trackNumber, this.trackNumber),
      discNumber: pick(discNumber, this.discNumber),
      comment: pick(comment, this.comment),
      lyrics: pick(lyrics, this.lyrics),
      hasCover: hasCover ?? this.hasCover,
      extras: extras ?? this.extras,
    );
  }

  /// Порядковый номер трека как число (из «3/12» → 3).
  int? get trackNo => int.tryParse((trackNumber ?? '').split('/').first.trim());
  int? get discNo => int.tryParse((discNumber ?? '').split('/').first.trim());

  Map<String, dynamic> toJson() => {
        if (title != null) 'title': title,
        if (grouping != null) 'grp': grouping,
        if (artist != null) 'artist': artist,
        if (album != null) 'album': album,
        if (albumArtist != null) 'albumArtist': albumArtist,
        if (genre != null) 'genre': genre,
        if (year != null) 'year': year,
        if (trackNumber != null) 'track': trackNumber,
        if (discNumber != null) 'disc': discNumber,
        if (hasCover) 'cover': true,
        // comment, lyrics и extras в кэш библиотеки не кладём — читаются из
        // файла при открытии редактора / экрана текста.
      };

  factory TrackTags.fromJson(Map<String, dynamic> j) => TrackTags(
        title: j['title'] as String?,
        grouping: j['grp'] as String?,
        artist: j['artist'] as String?,
        album: j['album'] as String?,
        albumArtist: j['albumArtist'] as String?,
        genre: j['genre'] as String?,
        year: j['year'] as String?,
        trackNumber: j['track'] as String?,
        discNumber: j['disc'] as String?,
        hasCover: j['cover'] == true,
      );
}

/// Что именно записать в файл.
class TagUpdate {
  final TrackTags tags;

  /// Ключи [ExtraField.key], которые нужно удалить из файла.
  final Set<String> removeExtras;

  /// Удалить встроенную обложку.
  final bool removeCover;

  /// Новая обложка (заменяет старую).
  final CoverArt? newCover;

  const TagUpdate(this.tags,
      {this.removeExtras = const {}, this.removeCover = false, this.newCover});

  bool get dropOldCover => removeCover || newCover != null;
}
