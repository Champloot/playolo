import 'dart:convert';
import 'dart:io';

/// Результат поиска в LRCLIB (https://lrclib.net) — открытой базе текстов,
/// в том числе синхронизированных (LRC). Ключ API не нужен.
class LyricsHit {
  final int id;
  final String track;
  final String artist;
  final String? album;
  final Duration? duration;
  final bool instrumental;
  final String? plain;
  final String? synced;

  const LyricsHit({
    required this.id,
    required this.track,
    required this.artist,
    this.album,
    this.duration,
    this.instrumental = false,
    this.plain,
    this.synced,
  });

  factory LyricsHit.fromJson(Map<String, dynamic> j) {
    String? s(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
    final d = j['duration'];
    return LyricsHit(
      id: (j['id'] as num?)?.toInt() ?? 0,
      track: s(j['trackName']) ?? s(j['name']) ?? '?',
      artist: s(j['artistName']) ?? '?',
      album: s(j['albumName']),
      duration: d is num ? Duration(milliseconds: (d * 1000).round()) : null,
      instrumental: j['instrumental'] == true,
      plain: s(j['plainLyrics']),
      synced: s(j['syncedLyrics']),
    );
  }
}

class LrcLib {
  static const _host = 'lrclib.net';
  static const _ua = 'playolo/1.0 (https://github.com/Champloot/playolo)';

  /// Ищет по названию и исполнителю; если пусто — общим запросом `q`.
  static Future<List<LyricsHit>> search({required String track, String artist = ''}) async {
    final t = track.trim(), a = artist.trim();
    if (t.isEmpty && a.isEmpty) return [];
    var hits = <LyricsHit>[];
    if (t.isNotEmpty) {
      hits = await _get({'track_name': t, if (a.isNotEmpty) 'artist_name': a});
    }
    if (hits.isEmpty) hits = await _get({'q': '$a $t'.trim()});
    // Сначала с синхронизацией.
    hits.sort((x, y) => (y.synced != null ? 1 : 0) - (x.synced != null ? 1 : 0));
    return hits;
  }

  static Future<List<LyricsHit>> _get(Map<String, String> params) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = _ua;
    try {
      final req = await client.getUrl(Uri.https(_host, '/api/search', params));
      final res = await req.close().timeout(const Duration(seconds: 20));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        throw HttpException('LRCLIB ответил ${res.statusCode}');
      }
      final data = jsonDecode(body);
      if (data is! List) return [];
      return data.whereType<Map>().map((e) => LyricsHit.fromJson(e.cast<String, dynamic>())).toList();
    } finally {
      client.close(force: true);
    }
  }
}
