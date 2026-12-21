import 'package:flutter_test/flutter_test.dart';
import 'package:playolo/core/lrc.dart';
import 'package:playolo/data/lrclib.dart';

void main() {
  test('LRC: метки, повторы, offset, метаданные', () {
    const text = '[ar:TK]\n[offset:+500]\n[00:01.50]первая\n[00:10.00][01:00.00]припев\n[00:05.2] <00:05.20>вторая';
    expect(Lrc.isSynced(text), isTrue);
    expect(Lrc.isSynced('просто текст\nбез меток'), isFalse);
    final l = Lrc.parse(text);
    expect(l.map((e) => e.text).toList(), ['первая', 'вторая', 'припев', 'припев']);
    expect(l[0].time, const Duration(seconds: 1));
    expect(l[1].time, const Duration(milliseconds: 4700));
    expect(Lrc.indexAt(l, Duration.zero), -1);
    expect(Lrc.indexAt(l, const Duration(seconds: 7)), 1);
    expect(Lrc.indexAt(l, const Duration(minutes: 5)), 3);
  });

  test('LRCLIB: разбор ответа', () {
    final h = LyricsHit.fromJson({
      'id': 1, 'trackName': 'Unravel', 'artistName': 'TK', 'albumName': null,
      'duration': 239.0, 'instrumental': false, 'plainLyrics': 'a', 'syncedLyrics': '[00:01.00]a',
    });
    expect(h.duration, const Duration(seconds: 239));
    expect(h.synced, isNotNull);
    expect(h.album, isNull);
  });
}
