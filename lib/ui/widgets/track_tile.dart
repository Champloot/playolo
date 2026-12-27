import 'package:material_ui/material_ui.dart';

import '../../data/playlists.dart';
import '../../data/track.dart';
import '../../services.dart';
import '../tag_editor_screen.dart';
import 'cover_image.dart';
import 'playlist_picker.dart';

/// Строка трека: тап — играть список с этого места, меню — действия.
class TrackTile extends StatelessWidget {
  final Track track;
  final List<Track> list;
  final int index;

  /// Дополнительный пункт меню (например, «Убрать из плейлиста»).
  final (String, VoidCallback)? extraAction;
  final Widget? leading;

  /// Плейлист, из которого показан список: у него своя скорость.
  final Playlist? playlist;

  /// Ключ источника для закладки «Продолжить».
  final String? origin;

  const TrackTile({
    super.key,
    required this.track,
    required this.list,
    required this.index,
    this.extraAction,
    this.leading,
    this.playlist,
    this.origin,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: Services.player.current,
      builder: (context, cur, _) {
        final playing = cur?.path == track.path;
        final cs = Theme.of(context).colorScheme;
        return ListTile(
          leading: leading ?? CoverImage(track: track),
          title: Text(track.displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: playing ? TextStyle(color: cs.primary, fontWeight: FontWeight.w600) : null),
          subtitle: Text(track.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => Services.player.playTracks(list, index, playlist: playlist, origin: origin),
          onLongPress: () => showTrackActions(context, track, extraAction: extraAction),
          trailing: IconButton(
            icon: const Icon(Icons.more_vert),
            onPressed: () => showTrackActions(context, track, extraAction: extraAction),
          ),
        );
      },
    );
  }
}

Future<void> showTrackActions(BuildContext context, Track t, {(String, VoidCallback)? extraAction}) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      void run(VoidCallback f) {
        Navigator.pop(ctx);
        f();
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(t.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(t.path, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.playlist_play),
              title: const Text('Играть следующим'),
              onTap: () => run(() => Services.player.playNext(t)),
            ),
            ListTile(
              leading: const Icon(Icons.queue_music),
              title: const Text('В конец очереди'),
              onTap: () => run(() => Services.player.addToQueue(t)),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: const Text('Добавить в плейлист'),
              onTap: () => run(() => pickPlaylistAndAdd(context, [t])),
            ),
            ListTile(
              leading: const Icon(Icons.edit_note),
              title: const Text('Теги и текст песни'),
              onTap: () => run(() => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => TagEditorScreen(path: t.path)))),
            ),
            if (extraAction != null)
              ListTile(
                leading: const Icon(Icons.remove_circle_outline),
                title: Text(extraAction.$1),
                onTap: () => run(extraAction.$2),
              ),
          ],
        ),
      );
    },
  );
}
