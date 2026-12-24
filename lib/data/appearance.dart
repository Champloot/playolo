import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'cover_cache.dart';
import 'track.dart';

enum AppThemeMode {
  system('Как в системе'),
  light('Светлая'),
  dark('Тёмная'),
  amoled('Чёрная (AMOLED)');

  final String label;
  const AppThemeMode(this.label);
}

enum ColorSource {
  cover('От обложки трека'),
  wallpaper('От обоев (Android 12+)'),
  manual('Свой цвет');

  final String label;
  const ColorSource(this.label);
}

enum PlayerBackground {
  blur('Размытая обложка'),
  gradient('Градиент'),
  plain('Однотонный');

  final String label;
  const PlayerBackground(this.label);
}

/// Настройки оформления + цвета, вычисленные из обложки текущего трека.
class Appearance extends ChangeNotifier {
  static const defaultSeed = Color(0xFFE0703C);
  static const palette = [
    Color(0xFFE0703C), Color(0xFFE53935), Color(0xFFD81B60), Color(0xFF8E24AA),
    Color(0xFF5E35B1), Color(0xFF3949AB), Color(0xFF1E88E5), Color(0xFF00897B),
    Color(0xFF43A047), Color(0xFF7CB342), Color(0xFFFDD835), Color(0xFF6D4C41),
  ];

  late File _file;
  AppThemeMode mode = AppThemeMode.system;
  ColorSource source = ColorSource.cover;
  Color seed = defaultSeed;
  PlayerBackground background = PlayerBackground.blur;

  /// Размер шрифта караоке в окне плеера (на весь экран — в 1.3 раза крупнее).
  static const lyricsMin = 18.0, lyricsMax = 40.0;
  double lyricsSize = 26;
  bool lyricsAlignLeft = false;

  /// Отступ между строками караоке в долях размера шрифта.
  static const gapMin = 0.4, gapMax = 3.6;
  double lyricsGap = 2.0;

  /// Схемы из обложки текущего трека (светлая, тёмная), если удалось вычислить.
  (ColorScheme, ColorScheme)? coverSchemes;
  final _coverCache = <String, (ColorScheme, ColorScheme)?>{};
  String? _coverFor;

  Future<void> init() async {
    final dir = await getApplicationSupportDirectory();
    _file = File(p.join(dir.path, 'appearance.json'));
    try {
      final j = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      mode = AppThemeMode.values.byName(j['mode'] as String? ?? mode.name);
      source = ColorSource.values.byName(j['source'] as String? ?? source.name);
      background = PlayerBackground.values.byName(j['background'] as String? ?? background.name);
      seed = Color(j['seed'] as int? ?? defaultSeed.toARGB32());
      lyricsSize = ((j['lyricsSize'] as num?)?.toDouble() ?? lyricsSize).clamp(lyricsMin, lyricsMax);
      lyricsAlignLeft = j['lyricsLeft'] == true;
      final gap = (j['lyricsGap'] as num?)?.toDouble();
      // 1.3 — прежнее значение по умолчанию (build 21): заменяем новым.
      if (gap != null && gap != 1.3) lyricsGap = gap.clamp(gapMin, gapMax);
    } catch (_) {}
  }

  Future<void> update({
    AppThemeMode? mode,
    ColorSource? source,
    Color? seed,
    PlayerBackground? background,
    double? lyricsSize,
    bool? lyricsAlignLeft,
    double? lyricsGap,
  }) {
    if (lyricsGap != null) this.lyricsGap = lyricsGap.clamp(gapMin, gapMax);
    if (lyricsSize != null) this.lyricsSize = lyricsSize.clamp(lyricsMin, lyricsMax);
    this.lyricsAlignLeft = lyricsAlignLeft ?? this.lyricsAlignLeft;
    this.mode = mode ?? this.mode;
    this.source = source ?? this.source;
    this.seed = seed ?? this.seed;
    this.background = background ?? this.background;
    notifyListeners();
    return _saving = _saving.then((_) => _save());
  }

  /// Записи идут строго по одной и через временный файл: ползунок вызывает
  /// update() десятки раз подряд, параллельная запись портила настройки.
  Future<void> _saving = Future.value();

  Future<void> _save() async {
    try {
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(flush: true, jsonEncode({
        'mode': mode.name,
        'source': source.name,
        'seed': seed.toARGB32(),
        'background': background.name,
        'lyricsSize': lyricsSize,
        'lyricsLeft': lyricsAlignLeft,
        'lyricsGap': lyricsGap,
      }));
      await tmp.rename(_file.path);
    } catch (_) {}
  }

  /// Вызывается при смене трека: пересчитать цвета из обложки.
  Future<void> trackChanged(Track? t) async {
    if (t == null || !t.tags.hasCover) {
      _coverFor = null;
      if (coverSchemes != null) {
        coverSchemes = null;
        notifyListeners();
      }
      return;
    }
    final key = '${t.path}|${t.modified}';
    _coverFor = key;
    if (_coverCache.containsKey(key)) {
      coverSchemes = _coverCache[key];
      notifyListeners();
      return;
    }
    final path = await CoverCache.instance.pathFor(t);
    (ColorScheme, ColorScheme)? res;
    if (path != null) {
      try {
        // Маленькой копии достаточно для подбора цвета и это быстро.
        final img = ResizeImage(FileImage(File(path)), width: 96);
        final light = await ColorScheme.fromImageProvider(provider: img, brightness: Brightness.light);
        final dark = await ColorScheme.fromImageProvider(provider: img, brightness: Brightness.dark);
        res = (light, dark);
      } catch (_) {}
    }
    _coverCache[key] = res;
    if (_coverFor == key) {
      coverSchemes = res;
      notifyListeners();
    }
  }

  ThemeMode get themeMode => switch (mode) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark || AppThemeMode.amoled => ThemeMode.dark,
      };

  /// Собирает светлую и тёмную темы с учётом источника цвета.
  (ThemeData, ThemeData) themes({ColorScheme? wallpaperLight, ColorScheme? wallpaperDark}) {
    ColorScheme light, dark;
    switch (source) {
      case ColorSource.cover when coverSchemes != null:
        (light, dark) = coverSchemes!;
      case ColorSource.wallpaper when wallpaperLight != null && wallpaperDark != null:
        light = wallpaperLight.harmonized();
        dark = wallpaperDark.harmonized();
      default:
        final s = source == ColorSource.manual ? seed : defaultSeed;
        light = ColorScheme.fromSeed(seedColor: s);
        dark = ColorScheme.fromSeed(seedColor: s, brightness: Brightness.dark);
    }
    if (mode == AppThemeMode.amoled) {
      dark = dark.copyWith(
        surface: Colors.black,
        surfaceContainerLowest: Colors.black,
        surfaceContainerLow: const Color(0xFF0A0A0A),
        surfaceContainer: const Color(0xFF111111),
        surfaceContainerHigh: const Color(0xFF1A1A1A),
        surfaceContainerHighest: const Color(0xFF222222),
      );
    }
    ThemeData t(ColorScheme cs) => ThemeData(colorScheme: cs, useMaterial3: true);
    return (t(light), t(dark));
  }
}

extension on ColorScheme {
  /// Схемы из обоев иногда приходят без части новых ролей — пересобираем от primary.
  ColorScheme harmonized() => ColorScheme.fromSeed(seedColor: primary, brightness: brightness);
}
