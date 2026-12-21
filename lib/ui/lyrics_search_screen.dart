import 'package:material_ui/material_ui.dart';

import '../core/lrc.dart';
import '../data/lrclib.dart';

String fmtDuration(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Поиск текста в LRCLIB. Возвращает выбранный текст (LRC или обычный).
class LyricsSearchScreen extends StatefulWidget {
  final String track;
  final String artist;

  /// Длительность трека, если известна, — чтобы подсветить подходящие варианты.
  final Duration? duration;
  const LyricsSearchScreen({super.key, required this.track, required this.artist, this.duration});

  @override
  State<LyricsSearchScreen> createState() => _LyricsSearchScreenState();
}

class _LyricsSearchScreenState extends State<LyricsSearchScreen> {
  late final _track = TextEditingController(text: widget.track);
  late final _artist = TextEditingController(text: widget.artist);
  List<LyricsHit>? _hits;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.track.trim().isNotEmpty) _search();
  }

  @override
  void dispose() {
    _track.dispose();
    _artist.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final hits = await LrcLib.search(track: _track.text, artist: _artist.text);
      if (mounted) setState(() => _hits = hits);
    } catch (e) {
      if (mounted) setState(() => _error = 'Не удалось связаться с LRCLIB: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _durationMatches(LyricsHit h) {
    final d = widget.duration, hd = h.duration;
    if (d == null || hd == null) return false;
    return (d - hd).abs() <= const Duration(seconds: 3);
  }

  Future<void> _open(LyricsHit h) async {
    final text = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => _Preview(hit: h)));
    if (text != null && mounted) Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hits = _hits;
    return Scaffold(
      appBar: AppBar(title: const Text('Текст из LRCLIB')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              children: [
                TextField(
                  controller: _track,
                  decoration: const InputDecoration(labelText: 'Название', border: OutlineInputBorder()),
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _artist,
                  decoration: const InputDecoration(labelText: 'Исполнитель', border: OutlineInputBorder()),
                  onSubmitted: (_) => _search(),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _loading ? null : _search,
                    icon: const Icon(Icons.search),
                    label: const Text('Искать'),
                  ),
                ),
              ],
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: _error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
                : hits == null
                    ? const SizedBox.shrink()
                    : hits.isEmpty
                        ? const Center(child: Text('Ничего не найдено. Попробуй убрать лишнее из названия.'))
                        : ListView.builder(
                            itemCount: hits.length,
                            itemBuilder: (_, i) {
                              final h = hits[i];
                              final match = _durationMatches(h);
                              return ListTile(
                                title: Text(h.track, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                  [h.artist, if (h.album != null) h.album!].join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: h.instrumental || (h.synced == null && h.plain == null) ? null : () => _open(h),
                                trailing: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    if (h.instrumental)
                                      const Text('инструментал')
                                    else if (h.synced != null)
                                      Text('синхр.', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600))
                                    else if (h.plain != null)
                                      const Text('текст')
                                    else
                                      const Text('—'),
                                    if (h.duration != null)
                                      Text(fmtDuration(h.duration!),
                                          style: TextStyle(color: match ? cs.primary : cs.onSurfaceVariant,
                                              fontWeight: match ? FontWeight.w600 : null)),
                                  ],
                                ),
                              );
                            },
                          ),
          ),
          if (widget.duration != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('Длительность твоего трека: ${fmtDuration(widget.duration!)} — совпадающие выделены',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
        ],
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  final LyricsHit hit;
  const _Preview({required this.hit});

  @override
  Widget build(BuildContext context) {
    final synced = hit.synced;
    final shown = synced != null ? Lrc.parse(synced).map((l) => '${fmtDuration(l.time)}  ${l.text}').join('\n') : hit.plain!;
    return Scaffold(
      appBar: AppBar(title: Text(hit.track, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SelectableText(shown, style: const TextStyle(height: 1.5)),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              if (hit.plain != null)
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, hit.plain),
                    child: const Text('Обычный текст'),
                  ),
                ),
              if (hit.plain != null && synced != null) const SizedBox(width: 12),
              if (synced != null)
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, synced),
                    child: const Text('Синхронный'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
