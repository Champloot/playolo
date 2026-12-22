import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/tags/tag_io.dart';
import '../core/tags/track_tags.dart';
import 'track.dart';

class AlbumGroup {
  final String title;
  final String artist;
  final List<Track> tracks;
  AlbumGroup(this.title, this.artist, this.tracks);
}

class SearchResult {
  final List<Track> tracks;
  final List<String> artists;
  final List<AlbumGroup> albums;
  const SearchResult(this.tracks, this.artists, this.albums);
}

/// Медиатека: сканирование папок, кэш тегов, группировки и поиск.
class Library extends ChangeNotifier {
  static const defaultFolders = ['/storage/emulated/0/Music', '/storage/emulated/0/Download'];

  late File _cacheFile;
  late File _settingsFile;

  List<String> folders = [...defaultFolders];
  List<Track> tracks = [];
  bool scanning = false;

  Map<String, List<Track>> artists = {};
  Map<String, AlbumGroup> albums = {};
  Map<String, List<Track>> byFolder = {};
  Map<String, List<Track>> genres = {};
  static const noGenre = 'Без жанра';
  final Map<String, Track> _byPath = {};

  Future<void> init() async {
    final dir = await getApplicationSupportDirectory();
    _cacheFile = File(p.join(dir.path, 'library.json'));
    _settingsFile = File(p.join(dir.path, 'settings.json'));
    try {
      final s = jsonDecode(await _settingsFile.readAsString()) as Map<String, dynamic>;
      folders = (s['folders'] as List).cast<String>();
    } catch (_) {}
    try {
      final list = jsonDecode(await _cacheFile.readAsString()) as List;
      tracks = list.map((e) => Track.fromJson((e as Map).cast<String, dynamic>())).toList();
      _rebuild();
    } catch (_) {}
  }

  Track? byPath(String path) => _byPath[path];

  Future<void> setFolders(List<String> f) async {
    folders = f;
    await _settingsFile.writeAsString(jsonEncode({'folders': folders}));
    notifyListeners();
    await scan();
  }

  Future<void> scan() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    try {
      final cache = {for (final t in tracks) t.path: t.toJson()};
      final roots = folders;
      final result = await _runScan(roots, cache);
      tracks = result.map(Track.fromJson).toList();
      _rebuild();
      await _save();
    } finally {
      scanning = false;
      notifyListeners();
    }
  }

  /// Обновить трек после правки тегов.
  Future<void> refresh(String path) async {
    final t = _byPath[path];
    if (t == null) return;
    final stat = File(path).statSync();
    final tags = await compute(TagIO.read, path);
    final i = tracks.indexWhere((x) => x.path == path);
    tracks[i] = t.withTags(tags, size: stat.size, modified: stat.modified.millisecondsSinceEpoch);
    _rebuild();
    await _save();
    notifyListeners();
  }

  Future<void> _save() async {
    await _cacheFile.writeAsString(jsonEncode(tracks.map((t) => t.toJson()).toList()));
  }

  void _rebuild() {
    tracks.sort((a, b) => a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase()));
    _byPath
      ..clear()
      ..addEntries(tracks.map((t) => MapEntry(t.path, t)));
    final ar = <String, List<Track>>{};
    final al = <String, AlbumGroup>{};
    final fo = <String, List<Track>>{};
    final ge = <String, List<Track>>{};
    for (final t in tracks) {
      ar.putIfAbsent(t.artist, () => []).add(t);
      // Треки без тега «Альбом» во вкладку альбомов не попадают.
      if (t.tags.album != null) {
        al.putIfAbsent(t.albumKey, () => AlbumGroup(t.album, t.albumArtist, [])).tracks.add(t);
      }
      fo.putIfAbsent(t.folder, () => []).add(t);
      // Несколько жанров в одном теге («Anime; Rock») — трек попадает в каждый.
      final gs = (t.tags.genre ?? '').split(';').map((g) => g.trim()).where((g) => g.isNotEmpty).toSet();
      for (final g in gs.isEmpty ? {noGenre} : gs) {
        ge.putIfAbsent(g, () => []).add(t);
      }
    }
    for (final a in al.values) {
      a.tracks.sort(Track.compareInAlbum);
    }
    // Папки — по номеру трека (аудиокниги, альбомы), без номера — по имени файла.
    for (final l in fo.values) {
      l.sort(Track.byNumber);
    }
    for (final l in ar.values) {
      l.sort((a, b) {
        final c = a.album.toLowerCase().compareTo(b.album.toLowerCase());
        return c != 0 ? c : Track.compareInAlbum(a, b);
      });
    }
    int byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    artists = Map.fromEntries(ar.entries.toList()..sort((a, b) => byName(a.key, b.key)));
    albums = Map.fromEntries(al.entries.toList()..sort((a, b) => byName(a.value.title, b.value.title)));
    genres = Map.fromEntries(ge.entries.toList()
      ..sort((a, b) => a.key == noGenre ? 1 : b.key == noGenre ? -1 : byName(a.key, b.key)));
    byFolder = Map.fromEntries(fo.entries.toList()..sort((a, b) => byName(a.key, b.key)));
  }

  /// Поиск: все слова запроса должны встретиться в тегах или имени файла.
  SearchResult search(String query) {
    final words = Track.normalize(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const SearchResult([], [], []);
    bool hit(String s) {
      final n = Track.normalize(s);
      return words.every(n.contains);
    }

    return SearchResult(
      tracks.where((t) => words.every(t.haystack.contains)).toList(),
      artists.keys.where(hit).toList(),
      albums.values.where((a) => hit('${a.title} ${a.artist}')).toList(),
    );
  }
}

/// Отдельная функция верхнего уровня, чтобы замыкание не захватило `this`.
Future<List<Map<String, dynamic>>> _runScan(List<String> roots, Map<String, Map<String, dynamic>> cache) =>
    Isolate.run(() => _scanIsolate(roots, cache));

List<Map<String, dynamic>> _scanIsolate(List<String> roots, Map<String, Map<String, dynamic>> cache) {
  final out = <Map<String, dynamic>>[];
  final seen = <String>{};
  void walk(Directory d) {
    List<FileSystemEntity> items;
    try {
      items = d.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    for (final e in items) {
      final name = p.basename(e.path);
      if (name.startsWith('.')) continue;
      if (e is Directory) {
        if (name == 'Android') continue;
        walk(e);
      } else if (e is File && TagIO.isAudio(e.path) && seen.add(e.path)) {
        try {
          final st = e.statSync();
          final mod = st.modified.millisecondsSinceEpoch;
          final c = cache[e.path];
          if (c != null && c['s'] == st.size && c['m'] == mod) {
            out.add(c);
            continue;
          }
          final TrackTags tags = TagIO.read(e.path);
          out.add({'p': e.path, 's': st.size, 'm': mod, 't': tags.toJson()});
        } catch (_) {}
      }
    }
  }

  for (final r in roots) {
    final d = Directory(r);
    if (d.existsSync()) walk(d);
  }
  return out;
}
