import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../core/lrc.dart';
import '../core/tags/tag_io.dart';
import '../data/appearance.dart';
import '../data/cover_cache.dart';
import '../data/track.dart';
import '../services.dart';
import 'queue_screen.dart';
import 'tag_editor_screen.dart';
import 'widgets/cover_image.dart';

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  bool _showLyrics = false;
  String? _lyricsFor;
  String? _lyrics;

  Future<void> _loadLyrics(Track t) async {
    final key = '${t.path}|${t.modified}';
    if (_lyricsFor == key) return;
    _lyricsFor = key;
    final tags = await compute(TagIO.read, t.path);
    if (mounted && _lyricsFor == key) setState(() => _lyrics = tags.lyrics);
  }

  @override
  Widget build(BuildContext context) {
    final h = Services.player;
    final p = h.player;
    return ValueListenableBuilder(
      valueListenable: h.current,
      builder: (context, t, _) {
        if (t == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Ничего не играет')),
          );
        }
        if (_showLyrics) _loadLyrics(t);
        final text = Theme.of(context).textTheme;
        return Stack(
          children: [
            // Отдельный слой: размытие не пересчитывается при каждом тике позиции.
            Positioned.fill(child: RepaintBoundary(child: _PlayerBackground(track: t))),
            Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                actions: [
                  IconButton(
                    icon: Icon(_showLyrics ? Icons.lyrics : Icons.lyrics_outlined),
                    tooltip: 'Текст песни',
                    onPressed: () => setState(() => _showLyrics = !_showLyrics),
                  ),
                  IconButton(
                    icon: const Icon(Icons.queue_music),
                    tooltip: 'Очередь',
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QueueScreen())),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_note),
                    tooltip: 'Теги',
                    onPressed: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => TagEditorScreen(path: t.path)));
                      _lyricsFor = null;
                      if (mounted) setState(() {});
                    },
                  ),
                ],
              ),
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    children: [
                      Expanded(
                        child: _showLyrics
                            ? _LyricsView(
                                lyrics: _lyrics,
                                onAdd: () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (_) => TagEditorScreen(path: t.path, focusLyrics: true)),
                                  );
                                  _lyricsFor = null;
                                  if (mounted) setState(() {});
                                },
                              )
                            : Center(
                                child: LayoutBuilder(
                                  builder: (_, c) => Hero(
                                    tag: 'cover',
                                    child: CoverImage(
                                      track: t,
                                      size: c.biggest.shortestSide.clamp(100, 420),
                                      radius: 16,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        t.displayTitle,
                        style: text.titleLarge,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(t.subtitle, style: text.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 12),
                      _Seek(player: p),
                      StreamBuilder(
                        stream: p.playerStateStream,
                        builder: (_, _) => Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            StreamBuilder<bool>(
                              stream: p.shuffleModeEnabledStream,
                              builder: (_, s) => IconButton(
                                icon: Icon(
                                  Icons.shuffle,
                                  color: s.data == true ? Theme.of(context).colorScheme.primary : null,
                                ),
                                onPressed: h.toggleShuffle,
                              ),
                            ),
                            IconButton(
                              iconSize: 40,
                              icon: const Icon(Icons.skip_previous),
                              onPressed: h.skipToPrevious,
                            ),
                            IconButton.filled(
                              iconSize: 48,
                              icon: Icon(p.playing ? Icons.pause : Icons.play_arrow),
                              onPressed: () => p.playing ? h.pause() : h.play(),
                            ),
                            IconButton(iconSize: 40, icon: const Icon(Icons.skip_next), onPressed: h.skipToNext),
                            StreamBuilder(
                              stream: p.loopModeStream,
                              builder: (_, s) => IconButton(
                                icon: Icon(
                                  s.data == LoopMode.one ? Icons.repeat_one : Icons.repeat,
                                  color: s.data == LoopMode.off || s.data == null
                                      ? null
                                      : Theme.of(context).colorScheme.primary,
                                ),
                                onPressed: h.cycleRepeat,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Фон экрана плеера по настройке: размытая обложка, градиент или однотонный.
class _PlayerBackground extends StatefulWidget {
  final Track track;
  const _PlayerBackground({required this.track});

  @override
  State<_PlayerBackground> createState() => _PlayerBackgroundState();
}

class _PlayerBackgroundState extends State<_PlayerBackground> {
  String? _cover;
  String? _key;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_PlayerBackground old) {
    super.didUpdateWidget(old);
    if (old.track.path != widget.track.path || old.track.modified != widget.track.modified) _load();
  }

  void _load() {
    final t = widget.track;
    final key = '${t.path}|${t.modified}';
    _key = key;
    CoverCache.instance.pathFor(t).then((p) {
      if (mounted && _key == key) setState(() => _cover = p);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Services.appearance,
      builder: (context, _) {
        final bg = Services.appearance.background;
        Widget child;
        if (bg == PlayerBackground.blur && _cover != null) {
          child = Stack(
            fit: StackFit.expand,
            children: [
              // Размываем маленькую копию — дёшево и без «ступенек».
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40, tileMode: TileMode.decal),
                child: Image.file(File(_cover!), fit: BoxFit.cover, cacheWidth: 96, gaplessPlayback: true),
              ),
              ColoredBox(color: cs.surface.withValues(alpha: 0.55)),
            ],
          );
        } else if (bg == PlayerBackground.plain) {
          child = ColoredBox(color: cs.surface);
        } else {
          child = DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [cs.primaryContainer, cs.surface, cs.surface],
                stops: const [0, 0.65, 1],
              ),
            ),
          );
        }
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 500),
          child: KeyedSubtree(key: ValueKey('$bg|$_cover|${cs.primary.toARGB32()}'), child: child),
        );
      },
    );
  }
}

class _LyricsView extends StatelessWidget {
  final String? lyrics;
  final VoidCallback onAdd;
  const _LyricsView({required this.lyrics, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    if (lyrics == null || lyrics!.trim().isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('У этого трека нет текста'),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: onAdd,
              icon: const Icon(Icons.content_paste),
              label: const Text('Вставить текст'),
            ),
          ],
        ),
      );
    }
    if (Lrc.isSynced(lyrics)) return _SyncedLyrics(text: lyrics!);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: SelectableText(
        lyrics!,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(height: 1.6),
      ),
    );
  }
}

/// Караоке-режим: текущая строка подсвечена и держится в верхней трети экрана,
/// тап по строке — перемотка к ней. Если пользователь сам листает, автопрокрутка
/// на несколько секунд отключается.
class _SyncedLyrics extends StatefulWidget {
  final String text;
  const _SyncedLyrics({required this.text});

  @override
  State<_SyncedLyrics> createState() => _SyncedLyricsState();
}

class _SyncedLyricsState extends State<_SyncedLyrics> {
  late List<LrcLine> _lines = Lrc.parse(widget.text);
  late List<GlobalKey> _keys = List.generate(_lines.length, (_) => GlobalKey());
  int _current = -2;
  DateTime _userScrolledAt = DateTime(0);

  @override
  void didUpdateWidget(_SyncedLyrics old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _lines = Lrc.parse(widget.text);
      _keys = List.generate(_lines.length, (_) => GlobalKey());
      _current = -2;
    }
  }

  void _follow(int idx) {
    if (idx == _current) return;
    _current = idx;
    if (DateTime.now().difference(_userScrolledAt) < const Duration(seconds: 4)) return;
    final i = idx < 0 ? 0 : idx;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[i].currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.35,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Services.player.player;
    final cs = Theme.of(context).colorScheme;
    final base = Theme.of(context).textTheme.titleMedium!;
    return NotificationListener<ScrollStartNotification>(
      // Только настоящий жест пальцем: у автопрокрутки dragDetails == null.
      onNotification: (n) {
        if (n.dragDetails != null) _userScrolledAt = DateTime.now();
        return false;
      },
      child: StreamBuilder<Duration>(
        stream: p.positionStream,
        builder: (context, snap) {
          final idx = Lrc.indexAt(_lines, snap.data ?? Duration.zero);
          _follow(idx);
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 120),
            child: Column(
              children: [
                for (var i = 0; i < _lines.length; i++)
                  InkWell(
                    key: _keys[i],
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => p.seek(_lines[i].time),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 20),
                      // Размер и жирность у всех строк одинаковые — текущая выделяется только
                      // цветом и лёгким увеличением без перерасчёта раскладки (нет «прыжков»).
                      child: AnimatedScale(
                        scale: i == idx ? 1.04 : 1.0,
                        duration: const Duration(milliseconds: 250),
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 250),
                          textAlign: TextAlign.center,
                          style: base.copyWith(
                            height: 1.4,
                            fontWeight: FontWeight.w600,
                            color: i == idx
                                ? cs.primary
                                : cs.onSurfaceVariant.withValues(alpha: i < idx ? 0.45 : 0.75),
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            child: Text(_lines[i].text.isEmpty ? '♪' : _lines[i].text, textAlign: TextAlign.center),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Seek extends StatefulWidget {
  final AudioPlayer player;
  const _Seek({required this.player});

  @override
  State<_Seek> createState() => _SeekState();
}

class _SeekState extends State<_Seek> {
  double? _drag;

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    return StreamBuilder<Duration>(
      stream: p.positionStream,
      builder: (context, snap) {
        final dur = p.duration ?? Duration.zero;
        final pos = snap.data ?? Duration.zero;
        final max = dur.inMilliseconds.toDouble();
        final value = (_drag ?? pos.inMilliseconds.toDouble()).clamp(0.0, max > 0 ? max : 1.0);
        return Column(
          children: [
            Slider(
              value: value,
              max: max > 0 ? max : 1,
              onChanged: max > 0 ? (v) => setState(() => _drag = v) : null,
              onChangeEnd: (v) {
                p.seek(Duration(milliseconds: v.round()));
                setState(() => _drag = null);
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_fmt(Duration(milliseconds: value.round()))),
                  Text(_fmt(dur)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
