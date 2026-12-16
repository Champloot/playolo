import 'package:material_ui/material_ui.dart';

import '../../data/playlists.dart';
import '../../data/track.dart';
import '../../services.dart';

Future<String?> askName(BuildContext context, {String title = 'Новый плейлист', String initial = ''}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Название'),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
      ],
    ),
  );
}

Future<void> pickPlaylistAndAdd(BuildContext context, List<Track> tracks) async {
  final pls = Services.playlists;
  final choice = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('Новый плейлист'),
            onTap: () => Navigator.pop(ctx, 'new'),
          ),
          for (final pl in pls.items)
            ListTile(
              leading: const Icon(Icons.queue_music),
              title: Text(pl.name),
              subtitle: Text('${pl.paths.length} треков'),
              onTap: () => Navigator.pop(ctx, pl),
            ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  Playlist? pl = choice is Playlist ? choice : null;
  if (choice == 'new') {
    final name = await askName(context);
    if (name == null || name.isEmpty) return;
    pl = await pls.create(name);
  }
  if (pl == null) return;
  await pls.add(pl, tracks.map((t) => t.path));
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Добавлено в «${pl.name}»: ${tracks.length}')));
  }
}
