import 'package:material_ui/material_ui.dart';

import '../data/appearance.dart';
import '../services.dart';

class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = Services.appearance;
    return ListenableBuilder(
      listenable: a,
      builder: (context, _) {
        final text = Theme.of(context).textTheme;
        Widget header(String s) =>
            Padding(padding: const EdgeInsets.fromLTRB(16, 20, 16, 4), child: Text(s, style: text.titleSmall));
        return Scaffold(
          appBar: AppBar(title: const Text('Оформление')),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              header('Тема'),
              RadioGroup<AppThemeMode>(
                groupValue: a.mode,
                onChanged: (v) => a.update(mode: v),
                child: Column(children: [
                  for (final m in AppThemeMode.values) RadioListTile<AppThemeMode>(value: m, title: Text(m.label)),
                ]),
              ),
              header('Цвета'),
              RadioGroup<ColorSource>(
                groupValue: a.source,
                onChanged: (v) => a.update(source: v),
                child: Column(children: [
                  for (final s in ColorSource.values)
                    RadioListTile<ColorSource>(
                      value: s,
                      title: Text(s.label),
                      subtitle: switch (s) {
                        ColorSource.cover => const Text('Интерфейс подстраивается под играющий трек'),
                        ColorSource.wallpaper => const Text('Material You — цвета из обоев телефона'),
                        ColorSource.manual => null,
                      },
                    ),
                ]),
              ),
              if (a.source == ColorSource.manual)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final c in Appearance.palette)
                        InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => a.update(seed: c),
                          child: CircleAvatar(
                            radius: 20,
                            backgroundColor: c,
                            child: c.toARGB32() == a.seed.toARGB32() ? const Icon(Icons.check, color: Colors.white) : null,
                          ),
                        ),
                    ],
                  ),
                ),
              header('Фон экрана плеера'),
              RadioGroup<PlayerBackground>(
                groupValue: a.background,
                onChanged: (v) => a.update(background: v),
                child: Column(children: [
                  for (final b in PlayerBackground.values) RadioListTile<PlayerBackground>(value: b, title: Text(b.label)),
                ]),
              ),
            ],
          ),
        );
      },
    );
  }
}
