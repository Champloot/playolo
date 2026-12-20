import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:playolo/core/tags/tag_io.dart';
import 'package:playolo/core/tags/track_tags.dart';

void main() {
  final dir = Platform.environment['REAL_DIR'];
  test('новая обложка и группа', () async {
    final png = File('$dir/new.png').readAsBytesSync();
    for (final f in Directory(dir!).listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      if (name.startsWith('orig_') || !TagIO.canWrite(f.path)) continue;
      final t = TagIO.read(f.path);
      await TagIO.write(f.path, TagUpdate(t.copyWith(grouping: 'Bleach — Opening 2'), newCover: CoverArt('image/png', png)));
      final t2 = TagIO.read(f.path);
      final c = TagIO.readCover(f.path);
      // ignore: avoid_print
      print('$name: grp=${t2.grouping} title=${t2.title} cover=${t2.hasCover} ${c?.mime} same=${c != null && c.data.length == png.length}');
      expect(t2.grouping, 'Bleach — Opening 2');
      expect(c!.data, png);
    }
  }, skip: dir == null ? 'REAL_DIR не задан' : false);
}
