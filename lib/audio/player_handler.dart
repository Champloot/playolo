import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../data/cover_cache.dart';
import '../data/playback_speeds.dart';
import '../data/playlists.dart';
import '../data/track.dart';

/// Воспроизведение: just_audio + audio_service (фон, уведомление,
/// кнопки гарнитуры, экран блокировки).
class PlayerHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  final player = AudioPlayer();

  /// Очередь в исходном порядке (перемешивание делает сам just_audio).
  final List<Track> _tracks = [];
  List<Track> get tracks => List.unmodifiable(_tracks);

  /// Текущий трек для UI.
  final current = ValueNotifier<Track?>(null);

  final PlaybackSpeeds _speeds;

  /// Плейлист, из которого запущена очередь (null — альбом, папка и т. д.).
  Playlist? playlist;

  PlayerHandler(this._speeds) {
    player.playbackEventStream.listen(_broadcast, onError: (_) {});
    player.playingStream.listen((_) => _broadcast(player.playbackEvent));
    player.shuffleModeEnabledStream.listen((_) => _broadcast(player.playbackEvent));
    player.speedStream.listen((_) => _broadcast(player.playbackEvent));
    player.loopModeStream.listen((_) => _broadcast(player.playbackEvent));
    // sequenceState, а не currentIndex: индекс может не поменяться при смене списка.
    player.sequenceStateStream.listen((s) => _onIndex(s.currentIndex));
    player.processingStateStream.listen((s) {
      if (s == ProcessingState.completed) {
        player.pause();
        player.seek(Duration.zero, index: 0);
      }
    });
  }

  // ------------------------------------------------------------ управление

  Future<void> playTracks(List<Track> list, int index, {bool shuffle = false, Playlist? playlist}) async {
    this.playlist = playlist;
    _tracks
      ..clear()
      ..addAll(list);
    _publishQueue();
    await player.setShuffleModeEnabled(false);
    await player.setAudioSources(
      list.map((t) => AudioSource.file(t.path, tag: t.path)).toList(),
      initialIndex: shuffle ? null : index,
    );
    if (shuffle) {
      await player.shuffle();
      await player.setShuffleModeEnabled(true);
      await player.seek(Duration.zero, index: player.effectiveIndices.first);
    }
    // Тот же трек мог играть и раньше — тогда _onIndex скорость не обновит.
    final cur = current.value;
    if (cur != null) await _applySpeed(cur);
    await player.play();
  }

  Future<void> addToQueue(Track t) async {
    if (_tracks.isEmpty) return playTracks([t], 0);
    _tracks.add(t);
    await player.addAudioSource(AudioSource.file(t.path, tag: t.path));
    _publishQueue();
  }

  Future<void> playNext(Track t) async {
    if (_tracks.isEmpty) return playTracks([t], 0);
    final at = (player.currentIndex ?? -1) + 1;
    _tracks.insert(at, t);
    await player.insertAudioSource(at, AudioSource.file(t.path, tag: t.path));
    _publishQueue();
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    _tracks.removeAt(index);
    await player.removeAudioSourceAt(index);
    _publishQueue();
  }

  Future<void> moveQueueItem(int from, int to) async {
    final t = _tracks.removeAt(from);
    _tracks.insert(to, t);
    await player.moveAudioSource(from, to);
    _publishQueue();
  }

  /// После правки тегов: обновить карточку в уведомлении и очереди.
  void trackUpdated(Track t) {
    var changed = false;
    for (var i = 0; i < _tracks.length; i++) {
      if (_tracks[i].path == t.path) {
        _tracks[i] = t;
        changed = true;
      }
    }
    if (!changed) return;
    _publishQueue();
    if (current.value?.path == t.path) _onIndex(player.currentIndex);
  }

  @override
  Future<void> play() => player.play();
  @override
  Future<void> pause() => player.pause();
  @override
  Future<void> stop() async {
    await player.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);
  @override
  Future<void> skipToNext() => player.seekToNext();
  @override
  Future<void> skipToPrevious() async {
    // Как в обычных плеерах: если трек играет дольше 3 с — в начало.
    if (player.position > const Duration(seconds: 3) || !player.hasPrevious) {
      return player.seek(Duration.zero);
    }
    return player.seekToPrevious();
  }

  @override
  Future<void> skipToQueueItem(int index) => player.seek(Duration.zero, index: index);

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final on = shuffleMode != AudioServiceShuffleMode.none;
    if (on) await player.shuffle();
    await player.setShuffleModeEnabled(on);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) => player.setLoopMode(switch (repeatMode) {
        AudioServiceRepeatMode.one => LoopMode.one,
        AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => LoopMode.all,
        AudioServiceRepeatMode.none => LoopMode.off,
      });

  Future<void> _applySpeed(Track t) async {
    final speed = _speeds.of(t, playlist: playlist);
    if (player.speed != speed) await player.setSpeed(speed);
  }

  double playlistSpeed(Playlist pl) => _speeds.ofPlaylist(pl) ?? 1.0;

  /// Скорость плейлиста из его меню; если он сейчас играет — применяется сразу.
  Future<void> setPlaylistSpeed(Playlist pl, double speed) async {
    final v = speed.clamp(PlaybackSpeeds.min, PlaybackSpeeds.max);
    unawaited(_speeds.setPlaylist(pl, v));
    if (playlist?.id == pl.id) await player.setSpeed(v);
  }

  /// Меняет скорость и запоминает её для плейлиста либо альбома/папки.
  Future<void> changeSpeed(double speed) async {
    final v = speed.clamp(PlaybackSpeeds.min, PlaybackSpeeds.max);
    final t = current.value, pl = playlist;
    if (pl != null) return setPlaylistSpeed(pl, v);
    if (t != null) unawaited(_speeds.set(t, v));
    await player.setSpeed(v);
  }

  Future<void> toggleShuffle() =>
      setShuffleMode(player.shuffleModeEnabled ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all);

  Future<void> cycleRepeat() => player.setLoopMode(switch (player.loopMode) {
        LoopMode.off => LoopMode.all,
        LoopMode.all => LoopMode.one,
        LoopMode.one => LoopMode.off,
      });

  // ------------------------------------------------------------- состояние

  MediaItem _item(Track t, {Uri? art}) => MediaItem(
        id: t.path,
        title: t.displayTitle,
        artist: t.tags.grouping != null ? [t.title, t.tags.artist].whereType<String>().join(' — ') : t.tags.artist,
        album: t.tags.album,
        duration: t.path == current.value?.path ? player.duration : null,
        artUri: art,
      );

  void _publishQueue() => queue.add(_tracks.map(_item).toList());

  Future<void> _onIndex(int? i) async {
    if (i == null || i < 0 || i >= _tracks.length) {
      current.value = null;
      return;
    }
    final t = _tracks[i];
    if (identical(current.value, t)) return;
    current.value = t;
    unawaited(_applySpeed(t));
    mediaItem.add(_item(t));
    final art = await _artFor(t);
    // Пока искали обложку, трек мог смениться.
    if (current.value?.path == t.path) {
      mediaItem.add(_item(t, art: art));
    }
  }

  Future<Uri?> _artFor(Track t) async {
    final path = await CoverCache.instance.pathFor(t);
    return path == null ? null : Uri.file(path);
  }

  void _broadcast(PlaybackEvent e) {
    final playing = player.playing;
    // Длительность становится известна после загрузки — обновим карточку.
    final cur = mediaItem.valueOrNull;
    if (cur != null && player.duration != null && cur.duration != player.duration) {
      mediaItem.add(cur.copyWith(duration: player.duration));
    }
    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[player.processingState]!,
      playing: playing,
      updatePosition: player.position,
      bufferedPosition: player.bufferedPosition,
      speed: player.speed,
      queueIndex: e.currentIndex,
      shuffleMode: player.shuffleModeEnabled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
      repeatMode: switch (player.loopMode) {
        LoopMode.off => AudioServiceRepeatMode.none,
        LoopMode.one => AudioServiceRepeatMode.one,
        LoopMode.all => AudioServiceRepeatMode.all,
      },
    ));
  }
}
