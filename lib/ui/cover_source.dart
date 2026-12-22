import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/tags/tag_io.dart';
import '../core/tags/track_tags.dart';
import '../data/track.dart';
import '../services.dart';
import 'cover_picker.dart';
import 'widgets/cover_image.dart';

/// Откуда взять обложку: галерея или другой трек.
/// [suggestions] — треки, которые показать первыми (тот же альбом/папка/список).
Future<CoverArt?> chooseCover(BuildContext context, {List<Track> suggestions = const []}) async {
  // Одна обложка на альбом/файл: не показываем пять одинаковых картинок подряд.
  final seen = <String>{};
  final sugg = <Track>[
    for (final t in suggestions)
      if (t.tags.hasCover && seen.add('${t.album}|${t.albumArtist}')) t,
  ];
  final choice = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Из галереи'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.library_music_outlined),
              title: const Text('Из другого трека…'),
              subtitle: const Text('Поиск по всей медиатеке'),
              onTap: () => Navigator.pop(ctx, 'search'),
            ),
            if (sugg.isNotEmpty) ...[
              const Divider(),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text('Взять у трека отсюда:'),
              ),
              for (final t in sugg)
                ListTile(
                  leading: CoverImage(track: t),
                  title: Text(t.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(t.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => Navigator.pop(ctx, t),
                ),
            ],
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return null;
  if (choice == 'gallery') return pickCover();
  Track? from = choice is Track ? choice : null;
  if (choice == 'search') {
    from = await Navigator.push<Track>(context, MaterialPageRoute(builder: (_) => const _TrackCoverPicker()));
  }
  if (from == null) return null;
  return compute(TagIO.readCover, from.path);
}

class _TrackCoverPicker extends StatefulWidget {
  const _TrackCoverPicker();

  @override
  State<_TrackCoverPicker> createState() => _TrackCoverPickerState();
}

class _TrackCoverPickerState extends State<_TrackCoverPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final all = Services.library.tracks.where((t) => t.tags.hasCover);
    final words = Track.normalize(_q).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final list = all.where((t) => words.every(t.haystack.contains)).take(300).toList();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Трек, исполнитель, альбом…', border: InputBorder.none),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: list.isEmpty
          ? const Center(child: Text('Нет треков с обложкой'))
          : ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) => ListTile(
                leading: CoverImage(track: list[i]),
                title: Text(list[i].displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(list[i].subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.pop(context, list[i]),
              ),
            ),
    );
  }
}
