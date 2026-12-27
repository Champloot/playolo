import 'package:material_ui/material_ui.dart';

import '../../data/playback_speeds.dart';
import '../../services.dart';

/// 1.0 → «1×», 1.25 → «1.25×».
String fmtSpeed(double v) => '${v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}×';

/// Кнопка с текущей скоростью; по тапу — выбор.
class SpeedButton extends StatelessWidget {
  const SpeedButton({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return StreamBuilder<double>(
      stream: Services.player.player.speedStream,
      builder: (context, s) {
        final v = s.data ?? 1.0;
        return TextButton.icon(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (_) => const _SpeedSheet(),
          ),
          style: TextButton.styleFrom(foregroundColor: v == 1.0 ? cs.onSurfaceVariant : cs.primary),
          icon: const Icon(Icons.speed, size: 20),
          label: Text(fmtSpeed(v)),
        );
      },
    );
  }
}

class _SpeedSheet extends StatelessWidget {
  const _SpeedSheet();

  static const _presets = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0];

  @override
  Widget build(BuildContext context) {
    final h = Services.player;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: ListenableBuilder(
        listenable: h.current,
        builder: (context, _) => StreamBuilder<double>(
          stream: h.player.speedStream,
          builder: (context, s) {
            final v = s.data ?? 1.0;
            final t = h.current.value;
            // Шаг 0.05 без накопления ошибки округления.
            void step(int d) => h.changeSpeed(((v * 20).round() + d) / 20);
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Скорость', style: text.titleMedium),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        iconSize: 32,
                        tooltip: 'Медленнее',
                        icon: const Icon(Icons.remove),
                        onPressed: v > PlaybackSpeeds.min ? () => step(-1) : null,
                      ),
                      SizedBox(
                        width: 120,
                        child: Text(fmtSpeed(v), style: text.headlineMedium, textAlign: TextAlign.center),
                      ),
                      IconButton(
                        iconSize: 32,
                        tooltip: 'Быстрее',
                        icon: const Icon(Icons.add),
                        onPressed: v < PlaybackSpeeds.max ? () => step(1) : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final x in _presets)
                        ChoiceChip(
                          label: Text(fmtSpeed(x)),
                          selected: v == x,
                          onSelected: (_) => h.changeSpeed(x),
                        ),
                    ],
                  ),
                  if (t != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Запоминается для ${PlaybackSpeeds.scopeLabel(t)}',
                      style: text.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
