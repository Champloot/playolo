import 'audio/player_handler.dart';
import 'data/appearance.dart';
import 'data/library.dart';
import 'data/playlists.dart';

/// Долгоживущие сервисы приложения. Создаются один раз в main().
class Services {
  static late final Library library;
  static late final Playlists playlists;
  static late final PlayerHandler player;
  static late final Appearance appearance;
}
