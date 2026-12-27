import 'package:material_ui/material_ui.dart';

import '../data/playlists.dart';
import '../data/track.dart';
import '../services.dart';
import 'bulk_edit_screen.dart';
import 'widgets/mini_player.dart';
import 'widgets/playlist_picker.dart';
import 'widgets/resume_tile.dart';
import 'widgets/speed_button.dart';
import 'widgets/track_tile.dart';

class PlaylistScreen extends StatelessWidget {
  final Playlist playlist;
  const PlaylistScreen({super.key, required this.playlist});

  @override
  Widget build(BuildContext context) {
    final pls = Services.playlists;
    final lib = Services.library;
    return ListenableBuilder(
      listenable: Listenable.merge([pls, lib]),
      builder: (context, _) {
        // Файлы, которых больше нет, показываем, но не играем.
        final tracks = <Track>[];
        final idx = <int>[];
        for (var i = 0; i < playlist.paths.length; i++) {
          final t = lib.byPath(playlist.paths[i]);
          if (t != null) {
            tracks.add(t);
            idx.add(i);
          }
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(playlist.name),
            actions: [
              IconButton(
                icon: const Icon(Icons.shuffle),
                onPressed: tracks.isEmpty
                    ? null
                    : () => Services.player.playTracks(tracks, 0, shuffle: true, playlist: playlist),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  switch (v) {
                    case 'speed':
                      await showPlaylistSpeed(context, playlist);
                    case 'sort_number' || 'sort_title' || 'sort_file':
                      final cmp = switch (v) {
                        'sort_number' => Track.byNumber,
                        'sort_title' => Track.byTitle,
                        _ => Track.byFile,
                      };
                      // Пропавшие файлы уезжают в конец.
                      await pls.sortPaths(playlist, (a, b) {
                        final ta = lib.byPath(a), tb = lib.byPath(b);
                        if (ta == null || tb == null) return (ta == null ? 1 : 0) - (tb == null ? 1 : 0);
                        return cmp(ta, tb);
                      });
                    case 'edit':
                      Navigator.push(context, MaterialPageRoute(builder: (_) => BulkEditScreen(tracks: tracks)));
                    case 'rename':
                      final n = await askName(context, title: 'Переименовать', initial: playlist.name);
                      if (n != null && n.isNotEmpty) await pls.rename(playlist, n);
                    case 'export':
                      final path = await pls.exportM3u(playlist);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Сохранено: $path')));
                      }
                    case 'delete':
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text('Удалить «${playlist.name}»?'),
                          content: const Text('Сами файлы останутся на месте.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
                            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Удалить')),
                          ],
                        ),
                      );
                      if (ok == true) {
                        await pls.delete(playlist);
                        if (context.mounted) Navigator.pop(context);
                      }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'speed', child: Text('Скорость плейлиста')),
                  PopupMenuItem(value: 'sort_number', child: Text('Упорядочить по номеру трека')),
                  PopupMenuItem(value: 'sort_title', child: Text('Упорядочить по названию')),
                  PopupMenuItem(value: 'sort_file', child: Text('Упорядочить по имени файла')),
                  PopupMenuItem(value: 'edit', child: Text('Изменить теги всех')),
                  PopupMenuItem(value: 'rename', child: Text('Переименовать')),
                  PopupMenuItem(value: 'export', child: Text('Сохранить как .m3u8')),
                  PopupMenuItem(value: 'delete', child: Text('Удалить плейлист')),
                ],
              ),
            ],
          ),
          body: tracks.isEmpty
              ? const Center(child: Text('Пусто. Добавляй треки через меню «⋮» у трека.'))
              : Column(
                  children: [
                    ResumeTile(origin: playlist.origin, tracks: tracks, playlist: playlist),
                    Expanded(
                      child: ReorderableListView.builder(
                        itemCount: tracks.length,
                        onReorderItem: (from, to) => pls.move(playlist, idx[from], idx[to]),
                        itemBuilder: (_, i) => TrackTile(
                          key: ValueKey('${playlist.paths[idx[i]]}#${idx[i]}'),
                          track: tracks[i],
                          list: tracks,
                          playlist: playlist,
                          index: i,
                          extraAction: ('Убрать из плейлиста', () => pls.removeAt(playlist, idx[i])),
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
