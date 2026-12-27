import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'playlists.dart';
import 'track.dart';

/// Запомненная скорость воспроизведения. Если играет плейлист — у него своя;
/// иначе она хранится для альбома, а у треков без альбома — для папки.
class PlaybackSpeeds {
  static const min = 0.5, max = 3.0;

  late File _file;
  final _speeds = <String, double>{};
  Future<void> _saving = Future.value();

  Future<void> init() async {
    final dir = await getApplicationSupportDirectory();
    _file = File(p.join(dir.path, 'speeds.json'));
    try {
      final j = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      j.forEach((k, v) => _speeds[k] = (v as num).toDouble().clamp(min, max));
    } catch (_) {}
  }

  static String _key(Track t) => t.tags.album != null ? 'album:${t.albumKey}' : 'folder:${t.folder}';

  /// На что действует скорость — подпись для интерфейса.
  static String scopeLabel(Track t) =>
      t.tags.album != null ? 'альбома «${t.album}»' : 'папки «${p.basename(t.folder)}»';

  /// Скорость плейлиста важнее; если она не задана — альбома/папки.
  double of(Track t, {Playlist? playlist}) =>
      (playlist == null ? null : ofPlaylist(playlist)) ?? _speeds[_key(t)] ?? 1.0;

  double? ofPlaylist(Playlist pl) => _speeds['playlist:${pl.id}'];

  /// 1× сохраняем явно, чтобы у плейлиста она перекрывала скорость альбома.
  Future<void> setPlaylist(Playlist pl, double speed) {
    _speeds['playlist:${pl.id}'] = speed;
    return _saving = _saving.then((_) => _save());
  }

  Future<void> set(Track t, double speed) {
    if (speed == 1.0) {
      _speeds.remove(_key(t));
    } else {
      _speeds[_key(t)] = speed;
    }
    return _saving = _saving.then((_) => _save());
  }

  Future<void> _save() async {
    try {
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(jsonEncode(_speeds), flush: true);
      await tmp.rename(_file.path);
    } catch (_) {}
  }
}
