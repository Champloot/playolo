
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/tags/tag_io.dart';
import '../../data/track.dart';

/// Обложка из тегов файла с небольшим LRU-кэшем в памяти.
class CoverImage extends StatefulWidget {
  final Track? track;
  final double size;
  final double radius;
  const CoverImage({super.key, required this.track, this.size = 48, this.radius = 8});

  static final _cache = <String, Uint8List?>{}; // LinkedHashMap: порядок вставки = LRU
  static const _max = 120;

  static void evict(String path) => _cache.removeWhere((k, _) => k.startsWith('$path|'));

  @override
  State<CoverImage> createState() => _CoverImageState();
}

class _CoverImageState extends State<CoverImage> {
  Uint8List? _bytes;
  String? _key;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CoverImage old) {
    super.didUpdateWidget(old);
    if (old.track?.path != widget.track?.path || old.track?.modified != widget.track?.modified) _load();
  }

  /// Синхронная часть без setState (вызывается до build), чтение файла — асинхронно.
  void _load() {
    final t = widget.track;
    if (t == null || !t.tags.hasCover) {
      _key = null;
      _bytes = null;
      return;
    }
    final key = '${t.path}|${t.modified}';
    _key = key;
    final cache = CoverImage._cache;
    if (cache.containsKey(key)) {
      final v = cache.remove(key);
      cache[key] = v; // поднять в LRU
      _bytes = v;
      return;
    }
    _bytes = null;
    _fetch(key, t.path);
  }

  Future<void> _fetch(String key, String path) async {
    final cover = await compute(TagIO.readCover, path);
    final cache = CoverImage._cache;
    cache[key] = cover?.data;
    while (cache.length > CoverImage._max) {
      cache.remove(cache.keys.first);
    }
    if (mounted && _key == key) setState(() => _bytes = cover?.data);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox.square(
        dimension: widget.size,
        child: _bytes != null
            ? Image.memory(_bytes!, fit: BoxFit.cover, gaplessPlayback: true,
                cacheWidth: (widget.size * MediaQuery.devicePixelRatioOf(context)).round(),
                errorBuilder: (_, _, _) => _placeholder(cs))
            : _placeholder(cs),
      ),
    );
  }

  Widget _placeholder(ColorScheme cs) => ColoredBox(
        color: cs.surfaceContainerHighest,
        child: Icon(Icons.music_note, size: widget.size * 0.5, color: cs.onSurfaceVariant),
      );
}
