import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../services.dart';
import 'home_screen.dart' show openList;
import 'widgets/cover_image.dart';
import 'widgets/mini_player.dart';
import 'widgets/track_tile.dart';

/// Поиск по названию, исполнителю, альбому, жанру, году и имени файла.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();
  SearchResult _r = const SearchResult([], [], []);

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _update(String s) => setState(() => _r = Services.library.search(s));

  @override
  Widget build(BuildContext context) {
    final header = Theme.of(context).textTheme.titleSmall;
    Widget section(String s) => Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text(s, style: header));
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _q,
          autofocus: true,
          onChanged: _update,
          decoration: const InputDecoration(hintText: 'Трек, исполнитель, альбом, жанр…', border: InputBorder.none),
        ),
        actions: [
          if (_q.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () {
                _q.clear();
                _update('');
              },
            ),
        ],
      ),
      body: ListView(
        children: [
          if (_r.artists.isNotEmpty) ...[
            section('Исполнители'),
            for (final a in _r.artists.take(10))
              ListTile(
                leading: const Icon(Icons.person),
                title: Text(a),
                onTap: () => openList(context, a, () => Services.library.artists[a] ?? []),
              ),
          ],
          if (_r.albums.isNotEmpty) ...[
            section('Альбомы'),
            for (final al in _r.albums.take(10))
              ListTile(
                leading: CoverImage(track: al.tracks.first),
                title: Text(al.title),
                subtitle: Text(al.artist),
                onTap: () => openList(context, al.title,
                    () => Services.library.albums['${al.artist}\u0000${al.title}']?.tracks ?? [],
                    album: true, origin: 'album:${al.artist}\u0000${al.title}'),
              ),
          ],
          if (_r.tracks.isNotEmpty) ...[
            section('Треки (${_r.tracks.length})'),
            for (var i = 0; i < _r.tracks.length && i < 200; i++)
              TrackTile(track: _r.tracks[i], list: _r.tracks, index: i),
          ],
          if (_q.text.isNotEmpty && _r.tracks.isEmpty && _r.artists.isEmpty && _r.albums.isEmpty)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Ничего не найдено'))),
        ],
      ),
      bottomNavigationBar: const MiniPlayer(),
    );
  }
}
