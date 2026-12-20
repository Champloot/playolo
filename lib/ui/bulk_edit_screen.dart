import 'package:material_ui/material_ui.dart';

import '../core/tags/junk_cleaner.dart';
import '../core/tags/tag_io.dart';
import '../core/tags/track_tags.dart';
import '../data/track.dart';
import '../services.dart';

/// Массовая правка: проставить альбом/исполнителя/год всем трекам,
/// пронумеровать по порядку, вычистить мусор.
class BulkEditScreen extends StatefulWidget {
  final List<Track> tracks;
  const BulkEditScreen({super.key, required this.tracks});

  @override
  State<BulkEditScreen> createState() => _BulkEditScreenState();
}

class _BulkEditScreenState extends State<BulkEditScreen> {
  late final _c = {
    for (final k in ['artist', 'album', 'albumArtist', 'genre', 'year']) k: TextEditingController(text: _common(k)),
  };
  bool _number = false;
  bool _clean = true;
  int? _done;

  List<Track> get _writable => widget.tracks.where((t) => TagIO.canWrite(t.path)).toList();

  /// Если у всех треков значение одинаковое — подставляем его.
  String _common(String k) {
    String? get(TrackTags t) => switch (k) {
          'artist' => t.artist,
          'album' => t.album,
          'albumArtist' => t.albumArtist,
          'genre' => t.genre,
          _ => t.year,
        };
    final vals = widget.tracks.map((t) => get(t.tags)).toSet();
    return vals.length == 1 ? (vals.first ?? '') : '';
  }

  Future<void> _apply() async {
    final list = _writable;
    setState(() => _done = 0);
    String? v(String k) {
      final s = _c[k]!.text.trim();
      return s.isEmpty ? null : s;
    }

    var errors = 0;
    for (var i = 0; i < list.length; i++) {
      final t = list[i];
      try {
        var tags = TagIO.read(t.path);
        var remove = <String>{};
        if (_clean) {
          final r = JunkCleaner.clean(tags, path: t.path);
          tags = r.tags;
          remove = r.junkExtras;
        }
        tags = tags.copyWith(
          artist: v('artist'),
          album: v('album'),
          albumArtist: v('albumArtist'),
          genre: v('genre'),
          year: v('year'),
          trackNumber: _number ? '${i + 1}/${list.length}' : null,
        );
        await TagIO.write(t.path, TagUpdate(tags, removeExtras: remove));
      } catch (_) {
        errors++;
      }
      if (mounted) setState(() => _done = i + 1);
    }
    await Services.library.scan();
    for (final t in list) {
      final nt = Services.library.byPath(t.path);
      if (nt != null) Services.player.trackUpdated(nt);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(errors == 0 ? 'Готово: ${list.length}' : 'Готово, ошибок: $errors'),
    ));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final n = _writable.length;
    final skipped = widget.tracks.length - n;
    return Scaffold(
      appBar: AppBar(title: Text('Теги для $n треков')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Пустое поле — оставить как есть у каждого трека.'),
          if (skipped > 0) Text('Пропущено (формат без поддержки тегов): $skipped'),
          const SizedBox(height: 16),
          for (final (k, label) in [
            ('artist', 'Исполнитель'),
            ('album', 'Альбом'),
            ('albumArtist', 'Исполнитель альбома'),
            ('genre', 'Жанр'),
            ('year', 'Год'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: _c[k],
                decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
              ),
            ),
          SwitchListTile(
            value: _number,
            onChanged: (v) => setState(() => _number = v),
            title: const Text('Пронумеровать треки по порядку списка'),
          ),
          SwitchListTile(
            value: _clean,
            onChanged: (v) => setState(() => _clean = v),
            title: const Text('Заодно убрать мусор'),
            subtitle: const Text('Сайты, «скачано с…», ссылки и рекламные поля'),
          ),
          const SizedBox(height: 16),
          if (_done != null) LinearProgressIndicator(value: n == 0 ? 1 : _done! / n),
          const SizedBox(height: 16),
          FilledButton(onPressed: _done != null || n == 0 ? null : _apply, child: const Text('Применить')),
        ],
      ),
    );
  }
}
