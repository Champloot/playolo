import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../now_playing_screen.dart';
import 'cover_image.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final player = Services.player;
    return ValueListenableBuilder(
      valueListenable: player.current,
      builder: (context, t, _) {
        if (t == null) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        return Material(
          color: cs.surfaceContainer,
          child: SafeArea(
            top: false,
            child: InkWell(
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NowPlayingScreen())),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  StreamBuilder(
                    stream: player.player.positionStream,
                    builder: (_, snap) {
                      final d = player.player.duration?.inMilliseconds ?? 0;
                      final pos = snap.data?.inMilliseconds ?? 0;
                      return LinearProgressIndicator(value: d > 0 ? (pos / d).clamp(0, 1) : 0, minHeight: 2);
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    child: Row(
                      children: [
                        Hero(tag: 'cover', child: CoverImage(track: t, size: 44)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text(t.tags.grouping != null ? '${t.title} • ${t.artist}' : t.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        ),
                        StreamBuilder(
                          stream: player.player.playingStream,
                          builder: (_, s) => IconButton(
                            iconSize: 32,
                            icon: Icon(s.data == true ? Icons.pause : Icons.play_arrow),
                            onPressed: () => s.data == true ? player.pause() : player.play(),
                          ),
                        ),
                        IconButton(icon: const Icon(Icons.skip_next), onPressed: player.skipToNext),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
