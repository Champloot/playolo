import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/tags/tag_io.dart';
import 'track.dart';

/// Обложки, вынутые из тегов в файлы на диске.
///
/// Раньше каждая строка списка читала обложку в своём isolate и держала
/// полные байты в памяти — на большой медиатеке это вешало UI. Теперь:
/// - обложка извлекается один раз в файл (ключ — путь + время изменения);
/// - одновременно извлекается не больше [_parallel] обложек;
/// - новые запросы обслуживаются первыми (то, что сейчас на экране);
/// - в интерфейс передаётся только путь, картинку декодирует Image.file
///   с уменьшением, а память ограничивает штатный ImageCache.
class CoverCache {
  CoverCache._();
  static final instance = CoverCache._();

  static const _parallel = 2;

  final Future<Directory> _dir = getTemporaryDirectory()
      .then((d) => Directory(p.join(d.path, 'covers'))..createSync(recursive: true));

  /// key → путь к файлу или null, если обложки нет.
  final _done = <String, String?>{};
  final _inFlight = <String, Completer<String?>>{};
  final _queue = <(String key, String src, Completer<String?>)>[];
  int _running = 0;

  static String _key(Track t) => '${t.path}|${t.modified}';

  /// Синхронно: уже известный результат (для первого кадра без мигания).
  String? cached(Track t, {required void Function(bool known) onKnown}) {
    final k = _key(t);
    onKnown(_done.containsKey(k));
    return _done[k];
  }

  Future<String?> pathFor(Track t) {
    if (!t.tags.hasCover) return Future.value(null);
    final k = _key(t);
    if (_done.containsKey(k)) return Future.value(_done[k]);
    final running = _inFlight[k];
    if (running != null) return running.future;
    final c = Completer<String?>();
    _inFlight[k] = c;
    _queue.add((k, t.path, c));
    _pump();
    return c.future;
  }

  void _pump() {
    while (_running < _parallel && _queue.isNotEmpty) {
      final (k, src, c) = _queue.removeLast(); // LIFO: свежие запросы — видимые строки
      _running++;
      _extract(k, src).then((path) {
        _done[k] = path;
        _inFlight.remove(k);
        c.complete(path);
      }).whenComplete(() {
        _running--;
        _pump();
      });
    }
  }

  Future<String?> _extract(String key, String src) async {
    final dir = (await _dir).path;
    final base = p.join(dir, '${key.hashCode.toUnsigned(32).toRadixString(16)}_${src.length}');
    for (final ext in const ['jpg', 'png']) {
      final f = File('$base.$ext');
      if (f.existsSync()) return f.path;
    }
    try {
      return await compute(_extractWorker, (src, base));
    } catch (_) {
      return null;
    }
  }
}

/// Выполняется в отдельном isolate: в основной возвращается только строка.
String? _extractWorker((String, String) args) {
  final (src, base) = args;
  final cover = TagIO.readCover(src);
  if (cover == null) return null;
  final path = '$base.${cover.mime.contains('png') ? 'png' : 'jpg'}';
  final tmp = File('$path.tmp')..writeAsBytesSync(cover.data, flush: true);
  tmp.renameSync(path);
  return path;
}
