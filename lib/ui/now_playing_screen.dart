import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../core/tags/tag_io.dart';
import '../data/track.dart';
import '../services.dart';
import 'lyrics_view.dart';
import 'queue_screen.dart';
import 'tag_editor_screen.dart';
import 'widgets/cover_image.dart';
import 'widgets/player_background.dart';
import 'widgets/speed_button.dart';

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
            Positioned.fill(
              child: RepaintBoundary(child: PlayerBackdrop(track: t)),
            ),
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
                            ? LyricsView(
                                lyrics: _lyrics,
                                onExpand: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const FullscreenLyricsScreen()),
                                ),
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
                  const SpeedButton(),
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
