import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../services.dart';

/// Папки, в которых искать музыку.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lib = Services.library;
    return ListenableBuilder(
      listenable: lib,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Папки с музыкой')),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.create_new_folder),
          label: const Text('Добавить'),
          onPressed: () async {
            final uri = await FilePicker.pickDirectory();
            final dir = uri == null ? null : uriToPath(uri);
            if (dir != null && !lib.folders.contains(dir)) await lib.setFolders([...lib.folders, dir]);
          },
        ),
        body: ListView(
          children: [
            for (final f in lib.folders)
              ListTile(
                leading: const Icon(Icons.folder),
                title: Text(f.replaceFirst('/storage/emulated/0', 'Память')),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => lib.setFolders(lib.folders.where((x) => x != f).toList()),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.restore),
              title: const Text('Вернуть по умолчанию'),
              subtitle: const Text('Music и Download'),
              onTap: () => lib.setFolders([...Library.defaultFolders]),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Треков в медиатеке: ${lib.tracks.length}${lib.scanning ? ' (сканирую…)' : ''}'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Доступ ко всем файлам у нас есть, поэтому SAF-URI папки переводим в обычный путь.
/// content://…/tree/primary%3AMusic%2FRock → /storage/emulated/0/Music/Rock
String? uriToPath(Uri uri) {
  if (uri.scheme == 'file') return uri.toFilePath();
  final segs = uri.pathSegments;
  final i = segs.indexOf('tree');
  if (i < 0 || i + 1 >= segs.length) return null;
  final doc = Uri.decodeComponent(segs[i + 1]);
  final colon = doc.indexOf(':');
  if (colon < 0) return null;
  final volume = doc.substring(0, colon);
  final rel = doc.substring(colon + 1);
  final root = volume == 'primary' ? '/storage/emulated/0' : '/storage/$volume';
  return rel.isEmpty ? root : '$root/$rel';
}
