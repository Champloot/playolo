import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'flac.dart';
import 'id3.dart';
import 'mp4.dart';
import 'track_tags.dart';

/// Единая точка чтения/записи тегов по расширению файла.
class TagIO {
  static const audioExtensions = {
    '.mp3', '.flac', '.m4a', '.m4b', '.aac', '.ogg', '.opus', '.wav', '.wma',
  };

  static bool isAudio(String path) => audioExtensions.contains(p.extension(path).toLowerCase());

  static const _id3 = {'.mp3', '.aac'}; // ADTS-AAC хранит теги в ID3, как MP3
  static const _mp4 = {'.m4a', '.m4b', '.mp4'};

  static bool canWrite(String path) {
    final e = p.extension(path).toLowerCase();
    return _id3.contains(e) || _mp4.contains(e) || e == '.flac';
  }

  static TrackTags read(String path) {
    final ext = p.extension(path).toLowerCase();
    if (!canWrite(path)) return TrackTags.empty;
    final f = File(path).openSync();
    try {
      if (_id3.contains(ext)) return Id3.readFile(f);
      if (_mp4.contains(ext)) return Mp4.readFile(f);
      return Flac.readFile(f);
    } catch (_) {
      return TrackTags.empty;
    } finally {
      f.closeSync();
    }
  }

  static CoverArt? readCover(String path) {
    final ext = p.extension(path).toLowerCase();
    try {
      final f = File(path).openSync();
      try {
        if (_mp4.contains(ext)) return Mp4.readCoverFile(f);
        if (_id3.contains(ext)) {
          final head = f.readSync(10);
          if (head.length < 10 || head[0] != 0x49 || head[1] != 0x44 || head[2] != 0x33) return null;
          final size = (head[6] & 0x7f) << 21 | (head[7] & 0x7f) << 14 | (head[8] & 0x7f) << 7 | (head[9] & 0x7f);
          f.setPositionSync(0);
          return Id3.readCover(f.readSync(10 + size));
        }
        if (ext == '.flac') {
          // Читаем все блоки метаданных подряд (без аудио).
          final len = f.lengthSync();
          final b = BytesBuilder(copy: false);
          var pos = 0;
          final head = f.readSync(10);
          if (head.length == 10 && head[0] == 0x49 && head[1] == 0x44 && head[2] == 0x33) {
            pos = 10 + ((head[6] & 0x7f) << 21 | (head[7] & 0x7f) << 14 | (head[8] & 0x7f) << 7 | (head[9] & 0x7f));
          }
          f.setPositionSync(pos);
          b.add(f.readSync(4));
          pos += 4;
          while (pos + 4 <= len) {
            f.setPositionSync(pos);
            final h = f.readSync(4);
            final l = h[1] << 16 | h[2] << 8 | h[3];
            b.add(h);
            b.add(f.readSync(l));
            pos += 4 + l;
            if (h[0] & 0x80 != 0) break;
          }
          return Flac.readCover(b.takeBytes());
        }
      } finally {
        f.closeSync();
      }
    } catch (_) {}
    return null;
  }

  /// Перезаписывает теги. Пишет во временный файл рядом и подменяет оригинал,
  /// чтобы при сбое не остаться с битым треком.
  static Future<void> write(String path, TagUpdate update) async {
    final ext = p.extension(path).toLowerCase();
    final src = File(path);
    final bytes = await src.readAsBytes();
    final Uint8List out = switch (ext) {
      _ when _id3.contains(ext) => Id3.rebuild(bytes, update),
      _ when _mp4.contains(ext) => Mp4.rebuild(bytes, update),
      '.flac' => Flac.rebuild(bytes, update),
      _ => throw UnsupportedError('Редактирование тегов пока только для MP3, AAC/M4A и FLAC'),
    };
    final tmp = File(p.join(p.dirname(path), '.${p.basename(path)}.playolo.tmp'));
    await tmp.writeAsBytes(out, flush: true);
    await tmp.rename(path);
  }
}
