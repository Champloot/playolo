import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../data/cover_cache.dart';
import '../../data/track.dart';

/// Обложка трека. Файл берётся из [CoverCache], декодируется в размере виджета.
class CoverImage extends StatefulWidget {
  final Track? track;
  final double size;
  final double radius;
  const CoverImage({super.key, required this.track, this.size = 48, this.radius = 8});

  @override
  State<CoverImage> createState() => _CoverImageState();
}

class _CoverImageState extends State<CoverImage> {
  String? _path;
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

  /// Синхронная часть без setState (вызывается до build), извлечение — асинхронно.
  void _load() {
    final t = widget.track;
    if (t == null || !t.tags.hasCover) {
      _key = null;
      _path = null;
      return;
    }
    final key = '${t.path}|${t.modified}';
    _key = key;
    var known = false;
    _path = CoverCache.instance.cached(t, onKnown: (k) => known = k);
    if (known) return;
    CoverCache.instance.pathFor(t).then((path) {
      if (mounted && _key == key) setState(() => _path = path);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final px = (widget.size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox.square(
        dimension: widget.size,
        child: _path != null
            ? Image.file(
                File(_path!),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                cacheWidth: px,
                errorBuilder: (_, _, _) => _placeholder(cs),
              )
            : _placeholder(cs),
      ),
    );
  }

  Widget _placeholder(ColorScheme cs) => ColoredBox(
        color: cs.surfaceContainerHighest,
        child: Icon(Icons.music_note, size: widget.size * 0.5, color: cs.onSurfaceVariant),
      );
}
