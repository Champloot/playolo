import 'package:material_ui/material_ui.dart';

import '../../data/playlists.dart';
import '../../data/track.dart';
import '../../services.dart';

String _fmt(Duration d) {
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  if (d.inHours == 0) return '${d.inMinutes}:$s';
  return '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:$s';
}

/// «Продолжить» с места остановки в этом плейлисте / альбоме / папке.
class ResumeTile extends StatelessWidget {
  final String origin;
  final List<Track> tracks;
  final Playlist? playlist;
  const ResumeTile({super.key, required this.origin, required this.tracks, this.playlist});

  @override
  Widget build(BuildContext context) {
    final h = Services.player;
    return ListenableBuilder(
      listenable: Listenable.merge([h.resume, h.current]),
      builder: (context, _) {
        final m = h.resume.mark(origin);
        if (m == null) return const SizedBox.shrink();
        final i = tracks.indexWhere((t) => t.path == m.path);
        // Файла уже нет, или этот трек и так открыт в плеере.
        if (i < 0 || (h.origin == origin && h.current.value?.path == m.path)) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        return ListTile(
          tileColor: cs.secondaryContainer,
          textColor: cs.onSecondaryContainer,
          iconColor: cs.onSecondaryContainer,
          leading: const Icon(Icons.play_circle_outline),
          title: const Text('Продолжить'),
          subtitle: Text('${tracks[i].displayTitle} • ${_fmt(m.position)}',
              maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => h.playTracks(tracks, i, playlist: playlist, origin: origin, position: m.position),
        );
      },
    );
  }
}
