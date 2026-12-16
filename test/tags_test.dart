import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playolo/core/tags/flac.dart';
import 'package:playolo/core/tags/id3.dart';
import 'package:playolo/core/tags/junk_cleaner.dart';
import 'package:playolo/core/tags/tag_io.dart';
import 'package:playolo/core/tags/track_tags.dart';

/// Фейковые «аудиоданные» — проверяем, что они не портятся при перезаписи.
final audio = Uint8List.fromList(List.generate(5000, (i) => (i * 7 + 0xFB) & 0xFF));

Uint8List id3v23(List<(String, List<int>)> frames, {bool v1 = false}) {
  final body = BytesBuilder();
  for (final (id, d) in frames) {
    body
      ..add(id.codeUnits)
      ..add([d.length >> 24 & 255, d.length >> 16 & 255, d.length >> 8 & 255, d.length & 255, 0, 0])
      ..add(d);
  }
  final size = body.length + 100;
  final b = BytesBuilder()
    ..add([0x49, 0x44, 0x33, 3, 0, 0, size >> 21 & 127, size >> 14 & 127, size >> 7 & 127, size & 127])
    ..add(body.toBytes())
    ..add(Uint8List(100))
    ..add(audio);
  if (v1) {
    final t = Uint8List(128);
    t.setAll(0, 'TAG'.codeUnits);
    t.setAll(3, 'Old title'.codeUnits);
    t.setAll(97, 'www.junk.ru'.codeUnits);
    t[127] = 17;
    b.add(t);
  }
  return b.toBytes();
}

List<int> cp1251Text(String s) {
  // Кодирование только кириллицы и ASCII — достаточно для теста.
  return [
    0,
    ...s.runes.map((r) {
      if (r < 0x80) return r;
      if (r >= 0x410 && r <= 0x44F) return r - 0x410 + 0xC0;
      if (r == 0x401) return 0xA8;
      if (r == 0x451) return 0xB8;
      throw ArgumentError();
    })
  ];
}

Uint8List flacFile(Map<String, String> comments, {bool picture = false}) {
  final b = BytesBuilder()..add('fLaC'.codeUnits);
  void block(int type, List<int> data, bool last) {
    b.add([(last ? 0x80 : 0) | type, data.length >> 16 & 255, data.length >> 8 & 255, data.length & 255]);
    b.add(data);
  }

  block(0, Uint8List(34), false);
  final vc = BytesBuilder();
  void le(int v) => vc.add([v & 255, v >> 8 & 255, v >> 16 & 255, v >> 24 & 255]);
  le(4);
  vc.add('test'.codeUnits);
  le(comments.length);
  comments.forEach((k, v) {
    final e = utf8.encode('$k=$v');
    le(e.length);
    vc.add(e);
  });
  block(4, vc.toBytes(), !picture);
  if (picture) {
    final pic = BytesBuilder()
      ..add([0, 0, 0, 3])
      ..add([0, 0, 0, 10])
      ..add('image/jpeg'.codeUnits)
      ..add([0, 0, 0, 0])
      ..add(Uint8List(16))
      ..add([0, 0, 0, 3, 1, 2, 3]);
    block(6, pic.toBytes(), true);
  }
  b.add(audio);
  return b.toBytes();
}

void main() {
  test('ID3v2.3: латиница-CP1251, UTF-16, URL и ID3v1', () {
    final f = id3v23([
      ('TIT2', cp1251Text('Кукла колдуна')),
      ('TPE1', [1, ...TextCodecHelper.utf16('Король и Шут')]),
      ('TCON', [0, ...'(17)'.codeUnits]),
      ('WXXX', [0, 0, ...'http://zaycev.net'.codeUnits]),
      ('APIC', [0, ...'image/jpeg'.codeUnits, 0, 3, 0, 1, 2, 3]),
    ], v1: true);
    final p = Id3.parse(f)!;
    final t = Id3.tagsFrom(p, f.sublist(f.length - 128));
    expect(t.title, 'Кукла колдуна');
    expect(t.artist, 'Король и Шут');
    expect(t.genre, 'Rock');
    expect(t.hasCover, isTrue);
    expect(t.comment, 'www.junk.ru');
    expect(t.extras.map((e) => e.value), contains('http://zaycev.net'));
    expect(Id3.readCover(f)!.data, [1, 2, 3]);
  });

  test('ID3: перезапись сохраняет аудио и обложку, пишет текст песни', () {
    final f = id3v23([
      ('TIT2', cp1251Text('Старое')),
      ('WXXX', [0, 0, ...'http://site.ru'.codeUnits]),
      ('APIC', [0, ...'image/png'.codeUnits, 0, 3, 0, 9, 9]),
    ], v1: true);
    final before = Id3.tagsFrom(Id3.parse(f), null);
    final wxxx = before.extras.firstWhere((e) => e.key.startsWith('WXXX')).key;
    final out = Id3.rebuild(
      f,
      TagUpdate(
        before.copyWith(title: 'Новое ё', artist: 'Артист', lyrics: 'Строка 1\nСтрока 2', year: '1996'),
        removeExtras: {wxxx},
      ),
    );
    final p = Id3.parse(out)!;
    expect(out.sublist(p.audioStart), audio, reason: 'аудио без ID3v1 и без изменений');
    final t = Id3.tagsFrom(p, null);
    expect(t.title, 'Новое ё');
    expect(t.artist, 'Артист');
    expect(t.year, '1996');
    expect(t.lyrics, 'Строка 1\nСтрока 2');
    expect(t.extras, isEmpty);
    expect(Id3.readCover(out)!.mime, 'image/png');

    // Повторная запись идемпотентна.
    final again = Id3.rebuild(out, TagUpdate(t));
    expect(Id3.tagsFrom(Id3.parse(again), null).lyrics, 'Строка 1\nСтрока 2');
  });

  test('ID3: файл без тега получает тег', () {
    final out = Id3.rebuild(audio, const TagUpdate(TrackTags(title: 'X')));
    final p = Id3.parse(out)!;
    expect(out.sublist(p.audioStart), audio);
    expect(Id3.tagsFrom(p, null).title, 'X');
  });

  test('FLAC: чтение, запись, обложка, неизвестные поля', () {
    final f = flacFile({'TITLE': 'Song', 'ARTIST': 'A', 'TRACKNUMBER': '3', 'TRACKTOTAL': '10', 'ENCODER': 'zaycev.net'},
        picture: true);
    final t = Flac.parseTags(f);
    expect(t.title, 'Song');
    expect(t.trackNumber, '3/10');
    expect(t.hasCover, isTrue);
    final enc = t.extras.single;
    final out = Flac.rebuild(f, TagUpdate(t.copyWith(lyrics: 'la la', title: 'Песня'), removeExtras: {enc.key}));
    final t2 = Flac.parseTags(out);
    expect(t2.title, 'Песня');
    expect(t2.lyrics, 'la la');
    expect(t2.trackNumber, '3/10');
    expect(t2.extras, isEmpty);
    expect(Flac.readCover(out)!.data, [1, 2, 3]);
    expect(out.sublist(out.length - audio.length), audio);
  });

  test('TagIO: запись на диск и быстрое чтение', () async {
    final dir = await Directory.systemTemp.createTemp('playolo');
    final mp3 = File('${dir.path}/a.mp3')..writeAsBytesSync(id3v23([('TIT2', cp1251Text('Тест'))]));
    await TagIO.write(mp3.path, const TagUpdate(TrackTags(title: 'Готово', album: 'Альбом')));
    final t = TagIO.read(mp3.path);
    expect(t.title, 'Готово');
    expect(t.album, 'Альбом');
    final fl = File('${dir.path}/b.flac')..writeAsBytesSync(flacFile({'TITLE': 'x'}, picture: true));
    expect(TagIO.read(fl.path).hasCover, isTrue);
    expect(TagIO.readCover(fl.path)!.data, [1, 2, 3]);
    await dir.delete(recursive: true);
  });

  group('JunkCleaner', () {
    test('чистит сайты и рекламу', () {
      expect(JunkCleaner.cleanValue('Кино - Группа крови (zaycev.net)'), 'Кино - Группа крови');
      expect(JunkCleaner.cleanValue('Numb [www.mp3party.net]'), 'Numb');
      expect(JunkCleaner.cleanValue('Believer (Official Audio)'), 'Believer');
      expect(JunkCleaner.cleanValue('Song | muzofond.fm'), 'Song');
      expect(JunkCleaner.cleanValue('Трек скачано с hitmo.org'), 'Трек');
      expect(JunkCleaner.cleanValue('My_Song_Name'), 'My Song Name');
      expect(JunkCleaner.cleanValue('Mr. Brightside'), 'Mr. Brightside');
      expect(JunkCleaner.cleanValue('Song (feat. Someone) (Remix)'), 'Song (feat. Someone) (Remix)');
      expect(JunkCleaner.cleanValue('Ms. Jackson'), 'Ms. Jackson');
    });

    test('делит «Исполнитель - Название» и берёт из имени файла', () {
      final r = JunkCleaner.clean(const TrackTags(title: 'Сплин - Выхода нет [muzmo.ru]'));
      expect(r.tags.artist, 'Сплин');
      expect(r.tags.title, 'Выхода нет');
      final r2 = JunkCleaner.clean(TrackTags.empty, path: '/x/03. Ария - Беспечный ангел (zaycev.net).mp3');
      expect(r2.tags.artist, 'Ария');
      expect(r2.tags.title, 'Беспечный ангел');
    });

    test('помечает мусорные доп. поля и комментарий', () {
      final r = JunkCleaner.clean(const TrackTags(
        title: 'Ok',
        comment: 'Скачано с сайта best-music.ru',
        extras: [ExtraField('WXXX#2', 'Ссылка', 'http://x.ru'), ExtraField('TBPM#3', 'BPM', '120')],
      ));
      expect(r.tags.comment, isNull);
      expect(r.junkExtras, {'WXXX#2'});
      expect(r.changes.length, 1);
    });
  });
}

class TextCodecHelper {
  static List<int> utf16(String s) => [0xFF, 0xFE, for (final u in s.codeUnits) ...[u & 255, u >> 8]];
}
