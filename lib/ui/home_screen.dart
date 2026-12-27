import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../data/track.dart';
import '../services.dart';
import 'appearance_screen.dart';
import 'cleanup_screen.dart';
import 'playlist_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'track_list_screen.dart';
import 'widgets/cover_image.dart';
import 'widgets/mini_player.dart';
import 'widgets/playlist_picker.dart';
import 'widgets/track_tile.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lib = Services.library;
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('playolo'),
          actions: [
            IconButton(
              icon: const Icon(Icons.search),
              tooltip: 'Поиск',
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen())),
            ),
            ListenableBuilder(
              listenable: lib,
              builder: (_, _) => lib.scanning
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : IconButton(icon: const Icon(Icons.refresh), tooltip: 'Пересканировать', onPressed: lib.scan),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                final page = switch (v) {
                  'clean' => const CleanupScreen(),
                  'look' => const AppearanceScreen(),
                  _ => const SettingsScreen(),
                };
                Navigator.push(context, MaterialPageRoute(builder: (_) => page));
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'clean', child: Text('Очистка тегов')),
                PopupMenuItem(value: 'folders', child: Text('Папки с музыкой')),
                PopupMenuItem(value: 'look', child: Text('Оформление')),
              ],
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Треки'),
              Tab(text: 'Исполнители'),
              Tab(text: 'Альбомы'),
              Tab(text: 'Жанры'),
              Tab(text: 'Папки'),
              Tab(text: 'Плейлисты'),
            ],
          ),
        ),
        body: ListenableBuilder(
          listenable: lib,
          builder: (context, _) {
            if (lib.tracks.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    lib.scanning
                        ? 'Ищу музыку…'
                        : 'Музыка не найдена.\nПроверь папки в меню → «Папки с музыкой».',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            // Без const: иначе после пересканирования Flutter не перерисует вкладки.
            return TabBarView(children: [
              _TracksTab(),
              _ArtistsTab(),
              _AlbumsTab(),
              _GenresTab(),
              _FoldersTab(),
              _PlaylistsTab(),
            ]);
          },
        ),
        bottomNavigationBar: const MiniPlayer(),
      ),
    );
  }
}

class _TracksTab extends StatelessWidget {
  const _TracksTab();

  @override
  Widget build(BuildContext context) {
    final tracks = Services.library.tracks;
    return ListView.builder(
      itemCount: tracks.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) {
          return ListTile(
            leading: const Icon(Icons.shuffle),
            title: Text('Перемешать все (${tracks.length})'),
            onTap: () => Services.player.playTracks(tracks, 0, shuffle: true),
          );
        }
        return TrackTile(track: tracks[i - 1], list: tracks, index: i - 1);
      },
    );
  }
}

void openList(BuildContext context, String title, List<Track> Function() source, {bool album = false, String? origin}) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => TrackListScreen(title: title, source: source, albumView: album, origin: origin)),
  );
}

class _ArtistsTab extends StatelessWidget {
  const _ArtistsTab();

  @override
  Widget build(BuildContext context) {
    final entries = Services.library.artists.entries.toList();
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (_, i) {
        final e = entries[i];
        return ListTile(
          leading: CircleAvatar(child: Text(e.key.characters.first.toUpperCase())),
          title: Text(e.key),
          subtitle: Text('${e.value.length} треков'),
          onTap: () => openList(context, e.key, () => Services.library.artists[e.key] ?? []),
        );
      },
    );
  }
}

class _AlbumsTab extends StatelessWidget {
  const _AlbumsTab();

  @override
  Widget build(BuildContext context) {
    final albums = Services.library.albums.entries.toList();
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.78,
      ),
      itemCount: albums.length,
      itemBuilder: (_, i) {
        final key = albums[i].key;
        final a = albums[i].value;
        final cover = a.tracks.firstWhere((t) => t.tags.hasCover, orElse: () => a.tracks.first);
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => openList(context, a.title, () => Services.library.albums[key]?.tracks ?? [],
              album: true, origin: 'album:$key'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(builder: (_, c) => CoverImage(track: cover, size: c.maxWidth, radius: 12)),
              const SizedBox(height: 6),
              Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(a.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        );
      },
    );
  }
}

class _GenresTab extends StatelessWidget {
  const _GenresTab();

  @override
  Widget build(BuildContext context) {
    final entries = Services.library.genres.entries.toList();
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (_, i) {
        final e = entries[i];
        return ListTile(
          leading: const Icon(Icons.local_offer_outlined),
          title: Text(e.key),
          subtitle: Text('${e.value.length} треков'),
          onTap: () => openList(context, e.key, () => Services.library.genres[e.key] ?? []),
        );
      },
    );
  }
}

class _FoldersTab extends StatelessWidget {
  const _FoldersTab();

  @override
  Widget build(BuildContext context) {
    final entries = Services.library.byFolder.entries.toList();
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (_, i) {
        final e = entries[i];
        return ListTile(
          leading: const Icon(Icons.folder),
          title: Text(p.basename(e.key)),
          subtitle: Text('${e.value.length} • ${e.key.replaceFirst('/storage/emulated/0', '')}',
              maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => openList(context, p.basename(e.key), () => Services.library.byFolder[e.key] ?? [],
              origin: 'folder:${e.key}'),
        );
      },
    );
  }
}

class _PlaylistsTab extends StatelessWidget {
  const _PlaylistsTab();

  @override
  Widget build(BuildContext context) {
    final pls = Services.playlists;
    return ListenableBuilder(
      listenable: pls,
      builder: (context, _) => ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('Новый плейлист'),
            onTap: () async {
              final name = await askName(context);
              if (name != null && name.isNotEmpty) await pls.create(name);
            },
          ),
          for (final pl in pls.items)
            ListTile(
              leading: const Icon(Icons.queue_music),
              title: Text(pl.name),
              subtitle: Text('${pl.paths.length} треков'),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => PlaylistScreen(playlist: pl))),
            ),
        ],
      ),
    );
  }
}
