import 'dart:isolate';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/tags/junk_cleaner.dart';
import '../core/tags/tag_io.dart';
import '../core/tags/track_tags.dart';
import '../services.dart';

class _Proposal {
  final String path;
  final CleanupResult result;
  final Map<String, String> extraLabels;
  bool selected = true;
  _Proposal(this.path, this.result, this.extraLabels);
}

/// Проходит по всей медиатеке и предлагает вычистить мусор из тегов.
/// Ничего не пишет без подтверждения.
class CleanupScreen extends StatefulWidget {
  const CleanupScreen({super.key});

  @override
  State<CleanupScreen> createState() => _CleanupScreenState();
}

class _CleanupScreenState extends State<CleanupScreen> {
  List<_Proposal>? _items;
  int? _done;

  @override
  void initState() {
    super.initState();
    _analyze();
  }

  Future<void> _analyze() async {
    final paths = Services.library.tracks.map((t) => t.path).where(TagIO.canWrite).toList();
    final res = await _findJunk(paths);
    if (mounted) setState(() => _items = res.map((x) => _Proposal(x.$1, x.$2, x.$3)).toList());
  }

  Future<void> _apply() async {
    final sel = _items!.where((x) => x.selected).toList();
    setState(() => _done = 0);
    var errors = 0;
    for (var i = 0; i < sel.length; i++) {
      final x = sel[i];
      try {
        await TagIO.write(x.path, TagUpdate(x.result.tags, removeExtras: x.result.junkExtras));
      } catch (_) {
        errors++;
      }
      if (mounted) setState(() => _done = i + 1);
    }
    await Services.library.scan();
    for (final x in sel) {
      final t = Services.library.byPath(x.path);
      if (t != null) Services.player.trackUpdated(t);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(errors == 0 ? 'Исправлено файлов: ${sel.length}' : 'Готово, ошибок: $errors'),
    ));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final selected = items?.where((x) => x.selected).length ?? 0;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Очистка тегов'),
        actions: [
          if (items != null && items.isNotEmpty)
            TextButton(
              onPressed: () => setState(() {
                final all = items.every((x) => x.selected);
                for (final x in items) {
                  x.selected = !all;
                }
              }),
              child: const Text('Все / ничего'),
            ),
        ],
      ),
      body: items == null
          ? const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Проверяю теги…'),
            ]))
          : items.isEmpty
              ? const Center(child: Text('Мусора не найдено 👌'))
              : Column(
                  children: [
                    if (_done != null) LinearProgressIndicator(value: selected == 0 ? 1 : _done! / selected),
                    Expanded(
                      child: ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (_, i) {
                          final x = items[i];
                          final lines = [
                            for (final c in x.result.changes) '${c.field}: «${c.before ?? ''}» → «${c.after ?? '—'}»',
                            for (final k in x.result.junkExtras) 'удалить ${x.extraLabels[k] ?? k}',
                          ];
                          return CheckboxListTile(
                            value: x.selected,
                            onChanged: _done != null ? null : (v) => setState(() => x.selected = v ?? false),
                            title: Text(p.basename(x.path), maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(lines.join('\n'), style: TextStyle(color: cs.onSurfaceVariant)),
                            isThreeLine: lines.length > 1,
                          );
                        },
                      ),
                    ),
                    SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _done != null || selected == 0 ? null : _apply,
                            child: Text('Исправить выбранные ($selected)'),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}

Future<List<(String, CleanupResult, Map<String, String>)>> _findJunk(List<String> paths) => Isolate.run(() {
      final out = <(String, CleanupResult, Map<String, String>)>[];
      for (final path in paths) {
        try {
          final t = TagIO.read(path);
          final r = JunkCleaner.clean(t, path: path);
          if (!r.isEmpty) {
            out.add((path, r, {for (final e in t.extras) e.key: '${e.label}: ${e.value}'}));
          }
        } catch (_) {}
      }
      return out;
    });
