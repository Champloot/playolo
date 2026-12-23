import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../data/appearance.dart';
import '../../data/cover_cache.dart';
import '../../data/track.dart';
import '../../services.dart';

/// Фон экрана плеера по настройке: размытая обложка, градиент или однотонный.
class PlayerBackdrop extends StatefulWidget {
  final Track track;
  const PlayerBackdrop({super.key, required this.track});

  @override
  State<PlayerBackdrop> createState() => PlayerBackgroundState();
}

class PlayerBackgroundState extends State<PlayerBackdrop> {
  String? _cover;
  String? _key;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PlayerBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.path != widget.track.path || oldWidget.track.modified != widget.track.modified) _load();
  }

  void _load() {
    final t = widget.track;
    final key = '${t.path}|${t.modified}';
    _key = key;
    CoverCache.instance.pathFor(t).then((p) {
      if (mounted && _key == key) setState(() => _cover = p);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Services.appearance,
      builder: (context, _) {
        final bg = Services.appearance.background;
        Widget child;
        if (bg == PlayerBackground.blur && _cover != null) {
          child = Stack(
            fit: StackFit.expand,
            children: [
              // Размываем маленькую копию — дёшево и без «ступенек».
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40, tileMode: TileMode.decal),
                child: Image.file(File(_cover!), fit: BoxFit.cover, cacheWidth: 96, gaplessPlayback: true),
              ),
              ColoredBox(color: cs.surface.withValues(alpha: 0.55)),
            ],
          );
        } else if (bg == PlayerBackground.plain) {
          child = ColoredBox(color: cs.surface);
        } else {
          child = DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [cs.primaryContainer, cs.surface, cs.surface],
                stops: const [0, 0.65, 1],
              ),
            ),
          );
        }
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 500),
          child: KeyedSubtree(key: ValueKey('$bg|$_cover|${cs.primary.toARGB32()}'), child: child),
        );
      },
    );
  }
}

