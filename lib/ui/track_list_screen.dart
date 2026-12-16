import 'package:material_ui/material_ui.dart';

import '../data/track.dart';
import '../services.dart';
import 'bulk_edit_screen.dart';
import 'widgets/mini_player.dart';
import 'widgets/playlist_picker.dart';
import 'widgets/track_tile.dart';

/// Список треков исполнителя / альбома / папки.
class TrackListScreen extends StatelessWidget {
  final String title;
  final List<Track> Function() source;
  final bool albumView;

  const TrackListScreen({super.key, required this.title, required this.source, this.albumView = false});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Services.library,
      builder: (context, _) {
        final tracks = source();
        return Scaffold(
          appBar: AppBar(
            title: Text(title),
            actions: [
              IconButton(
                icon: const Icon(Icons.shuffle),
                tooltip: 'Перемешать',
                onPressed: tracks.isEmpty ? null : () => Services.player.playTracks(tracks, 0, shuffle: true),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  switch (v) {
                    case 'queue':
                      for (final t in tracks) {
                        Services.player.addToQueue(t);
                      }
                    case 'playlist':
                      pickPlaylistAndAdd(context, tracks);
                    case 'edit':
                      Navigator.push(context, MaterialPageRoute(builder: (_) => BulkEditScreen(tracks: tracks)));
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'queue', child: Text('Всё в очередь')),
                  PopupMenuItem(value: 'playlist', child: Text('Всё в плейлист')),
                  PopupMenuItem(value: 'edit', child: Text('Изменить теги всех')),
                ],
              ),
            ],
          ),
          body: ListView.builder(
            itemCount: tracks.length,
            itemBuilder: (_, i) => TrackTile(
              track: tracks[i],
              list: tracks,
              index: i,
              leading: albumView
                  ? SizedBox(
                      width: 40,
                      child: Center(child: Text(tracks[i].tags.trackNo?.toString() ?? '–')),
                    )
                  : null,
            ),
          ),
          bottomNavigationBar: const MiniPlayer(),
        );
      },
    );
  }
}
