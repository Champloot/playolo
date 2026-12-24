import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/lrc.dart';
import '../core/tags/tag_io.dart';
import '../data/track.dart';
import '../services.dart';
import 'tag_editor_screen.dart';
import 'widgets/cover_image.dart';
import 'widgets/player_background.dart';

/// Текст песни: синхронный (караоке) или обычный. Размер и выравнивание —
/// из настроек оформления.
class LyricsView extends StatelessWidget {
  final String? lyrics;
  final VoidCallback onAdd;

  /// Кнопка «развернуть на весь экран»; null — не показывать.
  final VoidCallback? onExpand;

  /// Полноэкранный режим: текст крупнее, больше воздуха сверху.
  final bool fullscreen;

  const LyricsView({super.key, required this.lyrics, required this.onAdd, this.onExpand, this.fullscreen = false});

  @override
  Widget build(BuildContext context) {
    if (lyrics == null || lyrics!.trim().isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('У этого трека нет текста'),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(onPressed: onAdd, icon: const Icon(Icons.content_paste), label: const Text('Добавить текст')),
          ],
        ),
      );
    }
    final body = ListenableBuilder(
      listenable: Services.appearance,
      builder: (context, _) {
        final a = Services.appearance;
        // В полноэкранном режиме текст в ~1.3 раза крупнее, чем в окне плеера.
        final size = fullscreen ? a.lyricsSize * 1.3 : a.lyricsSize;
        final align = a.lyricsAlignLeft ? TextAlign.left : TextAlign.center;
        if (Lrc.isSynced(lyrics)) {
          return SyncedLyrics(text: lyrics!, fontSize: size, align: align, gap: a.lyricsGap, anchor: fullscreen ? 0.3 : 0.35);
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 4),
          child: SizedBox(
            width: double.infinity,
            child: SelectableText(
              lyrics!,
              textAlign: align,
              style: lyricsStyle(context, size).copyWith(height: 1.1 + a.lyricsGap * 0.2),
            ),
          ),
        );
      },
    );
    if (onExpand == null) return body;
    return Stack(
      children: [
        Positioned.fill(child: body),
        Positioned(
          top: 4,
          right: 0,
          child: IconButton.filledTonal(
            onPressed: onExpand,
            icon: const Icon(Icons.open_in_full),
            tooltip: 'Текст на весь экран',
          ),
        ),
      ],
    );
  }
}

TextStyle lyricsStyle(BuildContext context, double size) => TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w800,
      height: 1.18,
      letterSpacing: -0.4,
      color: Theme.of(context).colorScheme.onSurface,
    );

/// Караоке-режим: текущая строка яркая и держится на уровне [anchor] экрана,
/// остальные приглушены. Тап по строке — перемотка к ней. Если пользователь
/// сам листает, автопрокрутка на несколько секунд отключается.
class SyncedLyrics extends StatefulWidget {
  final String text;
  final double fontSize;
  final TextAlign align;
  final double anchor;

  /// Отступ между строками в долях размера шрифта.
  final double gap;
  const SyncedLyrics({
    super.key,
    required this.text,
    required this.fontSize,
    required this.align,
    required this.gap,
    this.anchor = 0.35,
  });

  @override
  State<SyncedLyrics> createState() => _SyncedLyricsState();
}

class _SyncedLyricsState extends State<SyncedLyrics> {
  late List<LrcLine> _lines = Lrc.parse(widget.text);
  late List<GlobalKey> _keys = List.generate(_lines.length, (_) => GlobalKey());
  int _current = -2;
  DateTime _userScrolledAt = DateTime(0);

  @override
  void didUpdateWidget(SyncedLyrics old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _lines = Lrc.parse(widget.text);
      _keys = List.generate(_lines.length, (_) => GlobalKey());
      _current = -2;
    } else if (old.fontSize != widget.fontSize || old.align != widget.align || old.gap != widget.gap) {
      // Размер поменялся — заново поставить текущую строку на место.
      final c = _current;
      _current = -2;
      _follow(c);
    }
  }

  void _follow(int idx) {
    if (idx == _current) return;
    _current = idx;
    if (DateTime.now().difference(_userScrolledAt) < const Duration(seconds: 4)) return;
    final i = idx < 0 ? 0 : idx;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = i < _keys.length ? _keys[i].currentContext : null;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx,
            alignment: widget.anchor, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Services.player.player;
    final cs = Theme.of(context).colorScheme;
    final base = lyricsStyle(context, widget.fontSize);
    final left = widget.align == TextAlign.left;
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
            padding: EdgeInsets.symmetric(vertical: MediaQuery.sizeOf(context).height * 0.3),
            child: Column(
              crossAxisAlignment: left ? CrossAxisAlignment.start : CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < _lines.length; i++)
                  InkWell(
                    key: _keys[i],
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => p.seek(_lines[i].time),
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: widget.fontSize * widget.gap / 2, horizontal: 8),
                      // Размер у всех строк одинаковый — раскладка не прыгает,
                      // текущая выделяется яркостью.
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 250),
                        textAlign: widget.align,
                        style: base.copyWith(
                          color: i == idx
                              ? cs.onSurface
                              : cs.onSurface.withValues(alpha: i < idx ? 0.22 : 0.32),
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: Text(_lines[i].text.isEmpty ? '♪' : _lines[i].text, textAlign: widget.align),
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

/// Текст на весь экран: фон, крупный текст, мини-плеер снизу, A− / A+.
class FullscreenLyricsScreen extends StatefulWidget {
  const FullscreenLyricsScreen({super.key});

  @override
  State<FullscreenLyricsScreen> createState() => _FullscreenLyricsScreenState();
}

class _FullscreenLyricsScreenState extends State<FullscreenLyricsScreen> {
  String? _for;
  String? _lyrics;

  Future<void> _load(Track t) async {
    final key = '${t.path}|${t.modified}';
    if (_for == key) return;
    _for = key;
    _lyrics = null;
    final tags = await compute(TagIO.read, t.path);
    if (mounted && _for == key) setState(() => _lyrics = tags.lyrics);
  }

  @override
  Widget build(BuildContext context) {
    final h = Services.player;
    final a = Services.appearance;
    return ValueListenableBuilder(
      valueListenable: h.current,
      builder: (context, t, _) {
        if (t == null) return Scaffold(appBar: AppBar());
        _load(t);
        return Stack(
          children: [
            Positioned.fill(child: RepaintBoundary(child: PlayerBackdrop(track: t))),
            Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                leading: IconButton(icon: const Icon(Icons.close_fullscreen), onPressed: () => Navigator.pop(context)),
                actions: [
                  IconButton(
                    tooltip: 'Мельче',
                    icon: const Icon(Icons.text_decrease),
                    onPressed: () => a.update(lyricsSize: a.lyricsSize - 2),
                  ),
                  IconButton(
                    tooltip: 'Крупнее',
                    icon: const Icon(Icons.text_increase),
                    onPressed: () => a.update(lyricsSize: a.lyricsSize + 2),
                  ),
                ],
              ),
              body: SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: LyricsView(
                          lyrics: _lyrics,
                          fullscreen: true,
                          onAdd: () async {
                            await Navigator.push(context,
                                MaterialPageRoute(builder: (_) => TagEditorScreen(path: t.path, focusLyrics: true)));
                            _for = null;
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                    ),
                    _MiniBar(track: t),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MiniBar extends StatelessWidget {
  final Track track;
  const _MiniBar({required this.track});

  @override
  Widget build(BuildContext context) {
    final h = Services.player;
    final p = h.player;
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(color: cs.surface.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StreamBuilder<Duration>(
            stream: p.positionStream,
            builder: (_, s) {
              final d = p.duration?.inMilliseconds ?? 0;
              final pos = s.data?.inMilliseconds ?? 0;
              return LinearProgressIndicator(value: d > 0 ? (pos / d).clamp(0, 1) : 0, minHeight: 3);
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
            child: Row(
              children: [
                CoverImage(track: track, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(track.displayTitle,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(track.tags.grouping != null ? '${track.title} • ${track.artist}' : track.artist,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                IconButton(icon: const Icon(Icons.skip_previous), onPressed: h.skipToPrevious),
                StreamBuilder<bool>(
                  stream: p.playingStream,
                  builder: (_, s) => IconButton(
                    iconSize: 32,
                    icon: Icon(s.data == true ? Icons.pause : Icons.play_arrow),
                    onPressed: () => s.data == true ? h.pause() : h.play(),
                  ),
                ),
                IconButton(icon: const Icon(Icons.skip_next), onPressed: h.skipToNext),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
