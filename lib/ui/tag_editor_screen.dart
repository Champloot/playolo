import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/tags/junk_cleaner.dart';
import '../core/tags/tag_io.dart';
import '../core/tags/track_tags.dart';
import '../data/track.dart';
import '../services.dart';
import 'cover_source.dart';
import 'lyrics_search_screen.dart';
import 'widgets/cover_image.dart';

/// Редактор тегов одного файла: поля, текст песни, очистка мусора,
/// удаление лишних полей и обложки.
class TagEditorScreen extends StatefulWidget {
  final String path;
  final bool focusLyrics;
  const TagEditorScreen({super.key, required this.path, this.focusLyrics = false});

  @override
  State<TagEditorScreen> createState() => _TagEditorScreenState();
}

class _TagEditorScreenState extends State<TagEditorScreen> {
  TrackTags? _orig;
  final _c = <String, TextEditingController>{
    for (final k in ['title', 'grouping', 'artist', 'album', 'albumArtist', 'genre', 'year', 'track', 'disc', 'comment', 'lyrics'])
      k: TextEditingController(),
  };
  final _removeExtras = <String>{};
  bool _removeCover = false;
  CoverArt? _newCover;
  bool _saving = false;
  bool _dirty = false;
  final _lyricsFocus = FocusNode();
  final _scroll = ScrollController();
  final _lyricsKey = GlobalKey();

  bool get _writable => TagIO.canWrite(widget.path);

  @override
  void initState() {
    super.initState();
    _load();
    for (final c in _c.values) {
      c.addListener(() {
        if (!_dirty && _orig != null) setState(() => _dirty = true);
      });
    }
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    _lyricsFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final t = await compute(TagIO.read, widget.path);
    _fill(t);
    setState(() {
      _orig = t;
      _dirty = false;
    });
    if (widget.focusLyrics) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _lyricsKey.currentContext;
        if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300));
        _lyricsFocus.requestFocus();
      });
    }
  }

  void _fill(TrackTags t) {
    // Нет тега — подставляем имя файла настоящим текстом, чтобы его можно было
    // скопировать и раскидать по полям.
    _c['title']!.text = t.title ?? p.basenameWithoutExtension(widget.path);
    _c['grouping']!.text = t.grouping ?? '';
    _c['artist']!.text = t.artist ?? '';
    _c['album']!.text = t.album ?? '';
    _c['albumArtist']!.text = t.albumArtist ?? '';
    _c['genre']!.text = t.genre ?? '';
    _c['year']!.text = t.year ?? '';
    _c['track']!.text = t.trackNumber ?? '';
    _c['disc']!.text = t.discNumber ?? '';
    _c['comment']!.text = t.comment ?? '';
    _c['lyrics']!.text = t.lyrics ?? '';
  }

  TrackTags _current() {
    String? v(String k) {
      final s = _c[k]!.text.trim();
      return s.isEmpty ? null : s;
    }

    return TrackTags(
      title: v('title'),
      grouping: v('grouping'),
      artist: v('artist'),
      album: v('album'),
      albumArtist: v('albumArtist'),
      genre: v('genre'),
      year: v('year'),
      trackNumber: v('track'),
      discNumber: v('disc'),
      comment: v('comment'),
      lyrics: _c['lyrics']!.text.trim().isEmpty ? null : _c['lyrics']!.text.trimRight(),
      hasCover: _orig?.hasCover ?? false,
      extras: _orig?.extras ?? const [],
    );
  }

  Future<void> _cleanup() async {
    final r = JunkCleaner.clean(_current(), path: widget.path);
    final newExtras = r.junkExtras.difference(_removeExtras);
    if (r.changes.isEmpty && newExtras.isEmpty) {
      _snack('Мусора не найдено');
      return;
    }
    final labels = {for (final e in _orig!.extras) e.key: e};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Предлагаемые исправления'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final c in r.changes) _ChangeRow(c.field, c.before, c.after),
              for (final k in newExtras) _ChangeRow(labels[k]?.label ?? k, labels[k]?.value, null),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Применить')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _fill(r.tags);
      _removeExtras.addAll(newExtras);
      _dirty = true;
    });
  }

  void _fromFileName() {
    final (artist, title) = JunkCleaner.fromFileName(widget.path);
    setState(() {
      if (title != null) _c['title']!.text = title;
      if (artist != null) _c['artist']!.text = artist;
    });
  }

  Future<void> _pasteLyrics() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) {
      _snack('Буфер обмена пуст');
      return;
    }
    // Чистим типичный мусор при копировании с сайтов: \r, лишние пустые строки.
    final cleaned = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((l) => l.trimRight())
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n');
    _c['lyrics']!.text = cleaned;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await TagIO.write(widget.path, TagUpdate(_current(), removeExtras: _removeExtras, removeCover: _removeCover, newCover: _newCover));
      await Services.library.refresh(widget.path);
      final t = Services.library.byPath(widget.path);
      if (t != null) Services.player.trackUpdated(t);
      if (mounted) {
        _snack('Сохранено');
        Navigator.pop(context, true);
      }
    } catch (e) {
      _snack('Не удалось сохранить: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickCover() async {
    try {
      final me = Services.library.byPath(widget.path);
      final lib = Services.library;
      // Сначала треки того же альбома, потом той же папки.
      final near = <Track>[
        if (me != null && me.tags.album != null) ...?lib.albums[me.albumKey]?.tracks,
        if (me != null) ...?lib.byFolder[me.folder],
      ].where((t) => t.path != widget.path).toList();
      final cover = await chooseCover(context, suggestions: near);
      if (cover == null) return;
      setState(() {
        _newCover = cover;
        _removeCover = false;
        _dirty = true;
      });
    } catch (e) {
      _snack('Не удалось открыть картинку: $e');
    }
  }

  Future<void> _searchLyrics() async {
    final h = Services.player;
    final playingThis = h.current.value?.path == widget.path;
    final title = _c['title']!.text.trim();
    final text = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => LyricsSearchScreen(
          track: title == p.basenameWithoutExtension(widget.path) ? '' : title,
          artist: _c['artist']!.text,
          duration: playingThis ? h.player.duration : null,
        ),
      ),
    );
    if (text != null) _c['lyrics']!.text = text;
  }

  Widget _coverRow(TrackTags orig, Track? track) {
    final hasAny = _newCover != null || (orig.hasCover && !_removeCover);
    Widget preview;
    if (_newCover != null) {
      preview = ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.memory(_newCover!.data, width: 96, height: 96, fit: BoxFit.cover, cacheWidth: 288),
      );
    } else {
      preview = Opacity(opacity: _removeCover ? 0.3 : 1, child: CoverImage(track: orig.hasCover ? track : null, size: 96));
    }
    return Row(
      children: [
        preview,
        const SizedBox(width: 16),
        if (_writable)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextButton.icon(
                  onPressed: _pickCover,
                  icon: const Icon(Icons.image_outlined),
                  label: Text(hasAny ? 'Заменить обложку' : 'Добавить обложку'),
                ),
                if (_newCover != null)
                  TextButton.icon(
                    onPressed: () => setState(() => _newCover = null),
                    icon: const Icon(Icons.undo),
                    label: const Text('Отменить замену'),
                  )
                else if (orig.hasCover)
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _removeCover = !_removeCover;
                      _dirty = true;
                    }),
                    icon: Icon(_removeCover ? Icons.undo : Icons.delete_outline),
                    label: Text(_removeCover ? 'Оставить обложку' : 'Удалить обложку'),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  void _snack(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Widget _field(String key, String label, {TextInputType? kb}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: _c[key],
          enabled: _writable,
          keyboardType: kb,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final orig = _orig;
    final track = Services.library.byPath(widget.path);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Выйти без сохранения?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Остаться')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Выйти')),
            ],
          ),
        );
        if (leave == true && context.mounted) {
          setState(() => _dirty = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Теги'),
          actions: [
            if (_writable) ...[
              IconButton(icon: const Icon(Icons.auto_fix_high), tooltip: 'Убрать мусор', onPressed: orig == null ? null : _cleanup),
              IconButton(icon: const Icon(Icons.drive_file_rename_outline), tooltip: 'Из имени файла', onPressed: _fromFileName),
            ],
          ],
        ),
        floatingActionButton: _writable && orig != null
            ? FloatingActionButton.extended(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save),
                label: const Text('Сохранить'),
              )
            : null,
        body: orig == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  Text(widget.path, style: Theme.of(context).textTheme.bodySmall),
                  if (!_writable)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Редактирование тегов пока поддерживается для MP3, AAC/M4A и FLAC.'),
                      ),
                    ),
                  const SizedBox(height: 12),
                  _coverRow(orig, track),
                  const SizedBox(height: 16),
                  _field('title', 'Название'),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextField(
                      controller: _c['grouping'],
                      enabled: _writable,
                      decoration: const InputDecoration(
                        labelText: 'Группа — подпись в списках',
                        helperText: 'Например «Bleach — Opening 2». Показывается вместо названия, '
                            'а название остаётся в файле и видно второй строкой.',
                        helperMaxLines: 3,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  _field('artist', 'Исполнитель'),
                  _field('album', 'Альбом'),
                  _field('albumArtist', 'Исполнитель альбома'),
                  Row(children: [
                    Expanded(child: _field('genre', 'Жанр')),
                    const SizedBox(width: 12),
                    SizedBox(width: 96, child: _field('year', 'Год', kb: TextInputType.number)),
                  ]),
                  Row(children: [
                    Expanded(child: _field('track', 'Трек № (3 или 3/12)')),
                    const SizedBox(width: 12),
                    Expanded(child: _field('disc', 'Диск №')),
                  ]),
                  _field('comment', 'Комментарий'),
                  const SizedBox(height: 4),
                  Text('Текст песни', key: _lyricsKey, style: Theme.of(context).textTheme.titleMedium),
                  if (_writable)
                    Wrap(
                      spacing: 4,
                      children: [
                        TextButton.icon(
                            onPressed: _searchLyrics, icon: const Icon(Icons.travel_explore), label: const Text('Найти')),
                        TextButton.icon(
                            onPressed: _pasteLyrics, icon: const Icon(Icons.content_paste), label: const Text('Вставить')),
                        TextButton.icon(
                            onPressed: () => _c['lyrics']!.clear(), icon: const Icon(Icons.clear), label: const Text('Очистить')),
                      ],
                    ),
                  TextField(
                    controller: _c['lyrics'],
                    focusNode: _lyricsFocus,
                    enabled: _writable,
                    minLines: 6,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      hintText: '«Найти» — поиск в базе LRCLIB (в т.ч. с таймингами), «Вставить» — из буфера',
                    ),
                  ),
                  if (orig.extras.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Text('Прочие поля в файле', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    for (final e in orig.extras)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(e.label),
                        subtitle: Text(
                          e.value,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _removeExtras.contains(e.key)
                              ? const TextStyle(decoration: TextDecoration.lineThrough)
                              : null,
                        ),
                        trailing: _writable
                            ? IconButton(
                                icon: Icon(_removeExtras.contains(e.key) ? Icons.undo : Icons.delete_outline),
                                onPressed: () => setState(() {
                                  _removeExtras.contains(e.key) ? _removeExtras.remove(e.key) : _removeExtras.add(e.key);
                                  _dirty = true;
                                }),
                              )
                            : null,
                      ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _ChangeRow extends StatelessWidget {
  final String field;
  final String? before;
  final String? after;
  const _ChangeRow(this.field, this.before, this.after);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(field, style: Theme.of(context).textTheme.labelMedium),
          if (before != null)
            Text(before!, style: TextStyle(color: cs.error, decoration: TextDecoration.lineThrough)),
          Text(after ?? '(удалить)', style: TextStyle(color: after == null ? cs.outline : cs.primary)),
        ],
      ),
    );
  }
}
