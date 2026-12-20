import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import '../services.dart';

/// Очередь в порядке воспроизведения. Перетаскивание — только без перемешивания.
class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final h = Services.player;
    final p = h.player;
    return Scaffold(
      appBar: AppBar(title: const Text('Очередь')),
      body: StreamBuilder<List<MediaItem>>(
        stream: h.queue,
        builder: (context, _) => StreamBuilder(
          stream: p.sequenceStateStream,
          builder: (context, _) {
            final tracks = h.tracks;
            final shuffled = p.shuffleModeEnabled;
            final order = shuffled ? p.effectiveIndices : List.generate(tracks.length, (i) => i);
            final cur = p.currentIndex;
            final cs = Theme.of(context).colorScheme;
            Widget tile(int pos) {
              final i = order[pos];
              final t = tracks[i];
              final active = i == cur;
              return ListTile(
                key: ValueKey('$i:${t.path}'),
                leading: active ? Icon(Icons.graphic_eq, color: cs.primary) : Text('${pos + 1}'),
                title: Text(t.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: active ? TextStyle(color: cs.primary, fontWeight: FontWeight.w600) : null),
                subtitle: Text(t.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => h.skipToQueueItem(i),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: active ? null : () => h.removeQueueItemAt(i),
                ),
              );
            }

            if (tracks.isEmpty || order.length != tracks.length) {
              return const Center(child: Text('Очередь пуста'));
            }
            if (shuffled) {
              return ListView.builder(itemCount: order.length, itemBuilder: (_, pos) => tile(pos));
            }
            return ReorderableListView.builder(
              itemCount: order.length,
              onReorderItem: h.moveQueueItem,
              itemBuilder: (_, pos) => tile(pos),
            );
          },
        ),
      ),
    );
  }
}
