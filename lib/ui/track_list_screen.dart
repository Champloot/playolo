import 'package:material_ui/material_ui.dart';

import '../data/track.dart';
import '../services.dart';
import 'bulk_edit_screen.dart';
import 'widgets/mini_player.dart';
import 'widgets/playlist_picker.dart';
import 'widgets/resume_tile.dart';
import 'widgets/track_tile.dart';

enum TrackSort {
  source('Как в источнике'),
  number('По номеру трека'),
  title('По названию'),
  file('По имени файла');

  final String label;
  const TrackSort(this.label);
}

/// Список треков исполнителя / альбома / папки / жанра.
class TrackListScreen extends StatefulWidget {
  final String title;
  final List<Track> Function() source;
  final bool albumView;

  /// Ключ закладки «Продолжить»; null — закладки у списка нет.
  final String? origin;

  const TrackListScreen({super.key, required this.title, required this.source, this.albumView = false, this.origin});

  @override
  State<TrackListScreen> createState() => _TrackListScreenState();
}

class _TrackListScreenState extends State<TrackListScreen> {
  TrackSort _sort = TrackSort.source;

  List<Track> _sorted(List<Track> src) {
    final l = [...src];
    switch (_sort) {
      case TrackSort.source:
        break;
      case TrackSort.number:
        l.sort(Track.byNumber);
      case TrackSort.title:
        l.sort(Track.byTitle);
      case TrackSort.file:
        l.sort(Track.byFile);
    }
    return l;
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final albumView = widget.albumView;
    return ListenableBuilder(
      listenable: Services.library,
      builder: (context, _) {
        final tracks = _sorted(widget.source());
        return Scaffold(
          appBar: AppBar(
            title: Text(title),
            actions: [
              IconButton(
                icon: const Icon(Icons.shuffle),
                tooltip: 'Перемешать',
                onPressed: tracks.isEmpty
                    ? null
                    : () => Services.player.playTracks(tracks, 0, shuffle: true, origin: widget.origin),
              ),
              PopupMenuButton<TrackSort>(
                icon: const Icon(Icons.sort),
                tooltip: 'Сортировка',
                initialValue: _sort,
                onSelected: (v) => setState(() => _sort = v),
                itemBuilder: (_) => [for (final v in TrackSort.values) PopupMenuItem(value: v, child: Text(v.label))],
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
          body: Column(
            children: [
              if (widget.origin != null) ResumeTile(origin: widget.origin!, tracks: tracks),
              Expanded(
                child: ListView.builder(
                  itemCount: tracks.length,
                  itemBuilder: (_, i) => TrackTile(
                    origin: widget.origin,
                    track: tracks[i],
                    list: tracks,
                    index: i,
                    leading: albumView
                        ? SizedBox(width: 40, child: Center(child: Text(tracks[i].tags.trackNo?.toString() ?? '–')))
                        : null,
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: const MiniPlayer(),
        );
      },
    );
  }
}
