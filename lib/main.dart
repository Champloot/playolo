import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import 'audio/player_handler.dart';
import 'data/library.dart';
import 'data/playlists.dart';
import 'services.dart';
import 'ui/home_screen.dart';
import 'ui/permission_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final library = Library();
  final playlists = Playlists();
  await Future.wait([library.init(), playlists.init()]);
  Services.library = library;
  Services.playlists = playlists;
  Services.player = await AudioService.init(
    builder: PlayerHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.champloot.playolo.playback',
      androidNotificationChannelName: 'Воспроизведение',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
  runApp(const PlayoloApp());
}

class PlayoloApp extends StatelessWidget {
  const PlayoloApp({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFE0703C), brightness: b),
          useMaterial3: true,
        );
    return MaterialApp(
      title: 'playolo',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: const PermissionGate(child: HomeScreen()),
    );
  }
}
