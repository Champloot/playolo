/// Строка синхронизированного текста.
class LrcLine {
  final Duration time;
  final String text;
  const LrcLine(this.time, this.text);
}

/// Разбор LRC: `[mm:ss.xx] строка`, несколько меток на строке, `[offset:±ms]`.
/// Пословные метки расширенного LRC (`<mm:ss.xx>`) пока просто вырезаются.
class Lrc {
  static final _stamp = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  static final _word = RegExp(r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>');
  static final _offset = RegExp(r'^\[offset:\s*([+-]?\d+)\]', caseSensitive: false);

  /// Похоже ли на синхронизированный текст (хотя бы пара строк с метками).
  static bool isSynced(String? text) {
    if (text == null) return false;
    var n = 0;
    for (final l in text.split('\n')) {
      if (_stamp.hasMatch(l.trimLeft()) && l.trimLeft().startsWith('[')) n++;
      if (n >= 2) return true;
    }
    return false;
  }

  static List<LrcLine> parse(String text) {
    var offsetMs = 0;
    final out = <LrcLine>[];
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      final off = _offset.firstMatch(line);
      if (off != null) {
        offsetMs = int.parse(off.group(1)!);
        continue;
      }
      final stamps = <Duration>[];
      var rest = line;
      while (true) {
        final m = _stamp.matchAsPrefix(rest);
        if (m == null) break;
        final frac = m.group(3) ?? '0';
        final ms = int.parse(frac.padRight(3, '0').substring(0, 3));
        stamps.add(Duration(minutes: int.parse(m.group(1)!), seconds: int.parse(m.group(2)!), milliseconds: ms));
        rest = rest.substring(m.end);
      }
      if (stamps.isEmpty) continue; // метаданные [ar:], [ti:] и пр.
      final t = rest.replaceAll(_word, '').trim();
      for (final s in stamps) {
        // Положительный offset в LRC означает «показывать раньше».
        final adj = s - Duration(milliseconds: offsetMs);
        out.add(LrcLine(adj.isNegative ? Duration.zero : adj, t));
      }
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    return out;
  }

  /// Индекс строки, которая звучит в момент [pos] (−1 — ещё до первой).
  static int indexAt(List<LrcLine> lines, Duration pos) {
    var lo = 0, hi = lines.length - 1, ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].time <= pos) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }
}
