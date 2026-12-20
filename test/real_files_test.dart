import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:playolo/core/tags/junk_cleaner.dart';
import 'package:playolo/core/tags/tag_io.dart';
import 'package:playolo/core/tags/track_tags.dart';

/// Проверка на настоящих файлах (например, сделанных ffmpeg):
/// REAL_DIR=<папка> flutter test test/real_files_test.dart
/// Все поддерживаемые файлы в папке будут ПЕРЕЗАПИСАНЫ.
void main() {
  final dir = Platform.environment['REAL_DIR'];
  test('реальные файлы', () async {
    final files = Directory(dir!).listSync().whereType<File>()
        .where((f) => TagIO.canWrite(f.path) && !f.path.split('/').last.startsWith('orig_'));
    for (final f in files) {
      final path = f.path;
      final t = TagIO.read(path);
      // ignore: avoid_print
      print('${f.uri.pathSegments.last} before: ${t.title} | ${t.artist} | ${t.album} | ${t.genre} | ${t.trackNumber} | ${t.comment} | cover=${t.hasCover} | extras=${t.extras.map((e) => '${e.label}=${e.value}').toList()}');
      final r = JunkCleaner.clean(t, path: path);
      await TagIO.write(path, TagUpdate(r.tags.copyWith(lyrics: 'Тёплое место,\nно улицы ждут', year: '2014'), removeExtras: r.junkExtras));
      final t2 = TagIO.read(path);
      // ignore: avoid_print
      print('${f.uri.pathSegments.last} after: ${t2.title} | ${t2.artist} | ${t2.album} | ${t2.genre} | ${t2.trackNumber} | ${t2.comment} | ${t2.year} | cover=${t2.hasCover} | lyrics=${t2.lyrics?.replaceAll('\n', '/')}');
      expect(t2.lyrics, 'Тёплое место,\nно улицы ждут');
      expect(t2.hasCover, t.hasCover);
    }
  }, skip: dir == null ? 'REAL_DIR не задан' : false);
}
