import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';

import '../core/tags/track_tags.dart';

/// Выбор картинки из галереи и подготовка к записи в теги.
/// Возвращает null, если пользователь ничего не выбрал.
Future<CoverArt?> pickCover() async {
  final f = await FilePicker.pickFile(type: FileType.image);
  if (f == null) return null;
  return prepareCover(await f.readAsBytes());
}

/// JPEG/PNG до ~1 МБ кладём как есть. Остальное (большие фото, WebP, HEIC)
/// уменьшаем до 1000 px по ширине и сохраняем в PNG — это понимают все плееры.
Future<CoverArt> prepareCover(Uint8List b) async {
  final isPng = b.length > 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;
  final isJpeg = b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;
  if ((isPng || isJpeg) && b.length <= 1024 * 1024) {
    return CoverArt(isPng ? 'image/png' : 'image/jpeg', b);
  }
  final probe = await ui.instantiateImageCodec(b);
  final first = (await probe.getNextFrame()).image;
  final w = first.width;
  first.dispose();
  final codec = await ui.instantiateImageCodec(b, targetWidth: w > 1000 ? 1000 : null);
  final img = (await codec.getNextFrame()).image;
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return CoverArt('image/png', png!.buffer.asUint8List());
}
