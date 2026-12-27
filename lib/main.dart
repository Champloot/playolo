import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';

import 'audio/player_handler.dart';
import 'data/appearance.dart';
import 'data/library.dart';
import 'data/playback_speeds.dart';
import 'data/playlists.dart';
import 'data/resume_store.dart';
import 'services.dart';
import 'ui/home_screen.dart';
import 'ui/permission_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final library = Library();
  final playlists = Playlists();
  final appearance = Appearance();
  final speeds = PlaybackSpeeds();
  final resume = ResumeStore();
  await Future.wait([library.init(), playlists.init(), appearance.init(), speeds.init(), resume.init()]);
  Services.appearance = appearance;
  Services.library = library;
  Services.playlists = playlists;
  Services.player = await AudioService.init(
    builder: () => PlayerHandler(speeds, resume),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.champloot.playolo.playback',
      androidNotificationChannelName: 'Воспроизведение',
      androidNotificationIcon: 'drawable/ic_stat_playolo',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
  // Цвета от обложки: пересчитываем при смене трека.
  // С задержкой: при быстром пролистывании треков тема не перекрашивается на каждом.
  Timer? themeDebounce;
  Services.player.current.addListener(() {
    themeDebounce?.cancel();
    themeDebounce = Timer(const Duration(milliseconds: 700),
        () => appearance.trackChanged(Services.player.current.value));
  });
  unawaited(Services.player.restore(library.byPath, playlists.items));
  runApp(const PlayoloApp());
}

class PlayoloApp extends StatelessWidget {
  const PlayoloApp({super.key});

  @override
  Widget build(BuildContext context) {
    final a = Services.appearance;
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) => ListenableBuilder(
        listenable: a,
        builder: (context, _) {
          final (light, dark) = a.themes(wallpaperLight: lightDynamic, wallpaperDark: darkDynamic);
          return MaterialApp(
            title: 'playolo',
            debugShowCheckedModeBanner: false,
            theme: light,
            darkTheme: dark,
            themeMode: a.themeMode,
            themeAnimationDuration: const Duration(milliseconds: 300),
            home: const PermissionGate(child: HomeScreen()),
          );
        },
      ),
    );
  }
}
