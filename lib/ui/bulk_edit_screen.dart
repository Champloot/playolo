import 'package:material_ui/material_ui.dart';

import '../core/tags/junk_cleaner.dart';
import '../core/tags/tag_io.dart';
import '../core/tags/track_tags.dart';
import '../data/track.dart';
import '../services.dart';
import 'cover_source.dart';
import 'widgets/cover_image.dart';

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
  CoverArt? _cover;
  bool _onlyMissing = false;
  bool _removeCover = false;
  late final Set<String> _selected = widget.tracks.where((t) => TagIO.canWrite(t.path)).map((t) => t.path).toSet();
  bool _clean = true;
  int? _done;

  List<Track> get _writable =>
      widget.tracks.where((t) => TagIO.canWrite(t.path) && _selected.contains(t.path)).toList();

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
        await TagIO.write(t.path, TagUpdate(tags, removeExtras: remove, newCover: _onlyMissing && t.tags.hasCover ? null : _cover, removeCover: _removeCover));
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
    final skipped = widget.tracks.where((t) => !TagIO.canWrite(t.path)).length;
    final busy = _done != null;
    return Scaffold(
      appBar: AppBar(title: Text('Теги: выбрано $n')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Пустое поле — оставить как есть у каждого трека.'),
          const SizedBox(height: 16),
          Builder(builder: (context) {
            final sel = _writable;
            final withCover = sel.where((t) => t.tags.hasCover).length;
            final cs = Theme.of(context).colorScheme;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Обложка', style: Theme.of(context).textTheme.titleMedium),
                Text('Есть у $withCover из ${sel.length} выбранных',
                    style: TextStyle(color: withCover < sel.length ? cs.error : cs.onSurfaceVariant)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (_cover != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(_cover!.data, width: 72, height: 72, fit: BoxFit.cover, cacheWidth: 216),
                      ),
                    if (_cover != null) const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextButton.icon(
                            onPressed: busy
                                ? null
                                : () async {
                                    try {
                                      final c = await chooseCover(context, suggestions: widget.tracks);
                                      if (c != null) {
                                        setState(() {
                                          _cover = c;
                                          _removeCover = false;
                                          // Если у части треков обложка уже есть — по умолчанию не трогаем их.
                                          _onlyMissing = withCover > 0 && withCover < sel.length;
                                        });
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(SnackBar(content: Text('Не удалось взять обложку: $e')));
                                      }
                                    }
                                  },
                            icon: const Icon(Icons.image_outlined),
                            label: Text(_cover == null ? 'Выбрать обложку…' : 'Другая обложка…'),
                          ),
                          if (_cover != null)
                            TextButton.icon(
                              onPressed: busy ? null : () => setState(() => _cover = null),
                              icon: const Icon(Icons.undo),
                              label: const Text('Не менять обложки'),
                            )
                          else if (withCover > 0)
                            TextButton.icon(
                              onPressed: busy ? null : () => setState(() => _removeCover = !_removeCover),
                              icon: Icon(_removeCover ? Icons.undo : Icons.delete_outline),
                              label: Text(_removeCover ? 'Не удалять обложки' : 'Удалить обложки у выбранных'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (_cover != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _onlyMissing,
                    onChanged: busy ? null : (v) => setState(() => _onlyMissing = v),
                    title: const Text('Только тем, у кого нет обложки'),
                    subtitle: Text(_onlyMissing
                        ? 'Получат: ${sel.length - withCover}, остальные не изменятся'
                        : 'Заменит обложку у всех ${sel.length}'),
                  ),
              ],
            );
          }),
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
          FilledButton(onPressed: busy || n == 0 ? null : _apply, child: Text('Применить к $n')),
          const SizedBox(height: 24),
          Row(
            children: [
              Text('Треки', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                          final all = widget.tracks.where((t) => TagIO.canWrite(t.path)).map((t) => t.path).toSet();
                          if (_selected.length == all.length) {
                            _selected.clear();
                          } else {
                            _selected.addAll(all);
                          }
                        }),
                child: const Text('Все / ничего'),
              ),
            ],
          ),
          for (final t in widget.tracks)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _selected.contains(t.path),
              onChanged: busy || !TagIO.canWrite(t.path)
                  ? null
                  : (v) => setState(() => v == true ? _selected.add(t.path) : _selected.remove(t.path)),
              secondary: CoverImage(track: t, size: 40),
              title: Text(t.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(t.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
      ),
    );
  }
}
