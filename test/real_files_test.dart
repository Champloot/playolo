import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:playolo/core/tags/junk_cleaner.dart';
import 'package:playolo/core/tags/tag_io.dart';
import 'package:playolo/core/tags/track_tags.dart';

/// Проверка на файлах, сделанных ffmpeg: REAL_DIR=<папка с a.mp3 и b.flac> flutter test test/real_files_test.dart
void main() {
  final dir = Platform.environment['REAL_DIR'];
  test('реальные файлы', () async {
    for (final f in ['a.mp3', 'b.flac']) {
      final path = '$dir/$f';
      final t = TagIO.read(path);
      // ignore: avoid_print
      print('$f before: ${t.title} | ${t.artist} | ${t.comment} | cover=${t.hasCover} | extras=${t.extras.map((e) => '${e.label}=${e.value}').toList()}');
      final r = JunkCleaner.clean(t, path: path);
      await TagIO.write(path, TagUpdate(r.tags.copyWith(lyrics: 'Тёплое место,\nно улицы ждут'), removeExtras: r.junkExtras));
      final t2 = TagIO.read(path);
      // ignore: avoid_print
      print('$f after: ${t2.title} | ${t2.artist} | ${t2.comment} | ${t2.year} | cover=${t2.hasCover} | lyrics=${t2.lyrics?.replaceAll('\n', '/')}');
      expect(t2.lyrics, isNotNull);
    }
  }, skip: dir == null ? 'REAL_DIR не задан' : false);
}
