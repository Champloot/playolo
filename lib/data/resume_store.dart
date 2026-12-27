import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Место остановки: трек и позиция в нём.
class Bookmark {
  final String path;
  final Duration position;
  const Bookmark(this.path, this.position);

  Map<String, dynamic> toJson() => {'p': path, 'ms': position.inMilliseconds};
  factory Bookmark.fromJson(Map<String, dynamic> j) =>
      Bookmark(j['p'] as String, Duration(milliseconds: (j['ms'] as num).toInt()));
}

/// Помнит, где остановилось воспроизведение:
/// - последняя очередь и позиция — восстанавливаются при запуске приложения;
/// - закладки по источникам (`playlist:…`, `album:…`, `folder:…`) — кнопка «Продолжить».
class ResumeStore extends ChangeNotifier {
  late File _queueFile; // большая, пишется только при смене очереди
  late File _marksFile; // маленькая, пишется каждые несколько секунд

  List<String> queue = [];
  String? origin;
  Bookmark? last;
  final _marks = <String, Bookmark>{};
  Future<void> _saving = Future.value();

  Future<void> init() async {
    final dir = await getApplicationSupportDirectory();
    _queueFile = File(p.join(dir.path, 'queue.json'));
    _marksFile = File(p.join(dir.path, 'bookmarks.json'));
    try {
      final j = jsonDecode(await _queueFile.readAsString()) as Map<String, dynamic>;
      queue = (j['queue'] as List).cast<String>();
      origin = j['origin'] as String?;
    } catch (_) {}
    try {
      final j = jsonDecode(await _marksFile.readAsString()) as Map<String, dynamic>;
      if (j['last'] != null) last = Bookmark.fromJson(j['last'] as Map<String, dynamic>);
      (j['marks'] as Map<String, dynamic>)
          .forEach((k, v) => _marks[k] = Bookmark.fromJson(v as Map<String, dynamic>));
    } catch (_) {}
  }

  Bookmark? mark(String origin) => _marks[origin];

  void saveQueue(List<String> paths, String? origin) {
    queue = paths;
    this.origin = origin;
    _write(_queueFile, {'queue': paths, 'origin': origin});
  }

  /// [origin] == null — обновить только последнюю позицию, не трогая закладку.
  void savePosition(Bookmark b, {String? origin}) {
    last = b;
    if (origin != null) _marks[origin] = b;
    _writeMarks();
  }

  /// Дослушано до конца — продолжать нечего.
  void clearMark(String origin) {
    if (_marks.remove(origin) != null) _writeMarks();
  }

  void _writeMarks() {
    notifyListeners();
    _write(_marksFile, {'last': last?.toJson(), 'marks': _marks.map((k, v) => MapEntry(k, v.toJson()))});
  }

  /// Записи по одной и через временный файл, чтобы не испортить данные.
  void _write(File f, Object data) {
    final json = jsonEncode(data);
    _saving = _saving.then((_) async {
      try {
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(json, flush: true);
        await tmp.rename(f.path);
      } catch (_) {}
    });
  }
}
