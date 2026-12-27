import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class Playlist {
  final String id;
  String name;
  final List<String> paths;
  Playlist(this.id, this.name, this.paths);

  /// Ключ источника для закладки «Продолжить».
  String get origin => 'playlist:$id';

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'paths': paths};
  factory Playlist.fromJson(Map<String, dynamic> j) =>
      Playlist(j['id'] as String, j['name'] as String, (j['paths'] as List).cast<String>());
}

/// Плейлисты хранятся у приложения в JSON; можно выгрузить в .m3u8.
class Playlists extends ChangeNotifier {
  late File _file;
  List<Playlist> items = [];

  Future<void> init() async {
    final dir = await getApplicationSupportDirectory();
    _file = File(p.join(dir.path, 'playlists.json'));
    try {
      items = (jsonDecode(await _file.readAsString()) as List)
          .map((e) => Playlist.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } catch (_) {}
  }

  Future<void> _save() async {
    await _file.writeAsString(jsonEncode(items.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  Future<Playlist> create(String name) async {
    final pl = Playlist(DateTime.now().microsecondsSinceEpoch.toString(), name, []);
    items.add(pl);
    await _save();
    return pl;
  }

  Future<void> rename(Playlist pl, String name) async {
    pl.name = name;
    await _save();
  }

  Future<void> delete(Playlist pl) async {
    items.remove(pl);
    await _save();
  }

  Future<void> add(Playlist pl, Iterable<String> paths) async {
    pl.paths.addAll(paths.where((x) => !pl.paths.contains(x)));
    await _save();
  }

  Future<void> removeAt(Playlist pl, int i) async {
    pl.paths.removeAt(i);
    await _save();
  }

  /// [to] — итоговая позиция элемента.
  Future<void> move(Playlist pl, int from, int to) async {
    final x = pl.paths.removeAt(from);
    pl.paths.insert(to, x);
    await _save();
  }

  Future<void> sortPaths(Playlist pl, int Function(String a, String b) compare) async {
    pl.paths.sort(compare);
    await _save();
  }

  /// Путь к файлу менялся? Обновляем ссылки (на будущее — переименование файлов).
  Future<void> replacePath(String from, String to) async {
    var changed = false;
    for (final pl in items) {
      for (var i = 0; i < pl.paths.length; i++) {
        if (pl.paths[i] == from) {
          pl.paths[i] = to;
          changed = true;
        }
      }
    }
    if (changed) await _save();
  }

  /// Выгрузка в /Music/Playlists/<имя>.m3u8 — чтобы плейлист видели другие плееры.
  Future<String> exportM3u(Playlist pl) async {
    final dir = Directory('/storage/emulated/0/Music/Playlists');
    await dir.create(recursive: true);
    final safe = pl.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final f = File(p.join(dir.path, '$safe.m3u8'));
    await f.writeAsString(['#EXTM3U', ...pl.paths].join('\n'));
    return f.path;
  }
}
