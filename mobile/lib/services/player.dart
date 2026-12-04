import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../models/station.dart';

enum PlayerStatus { idle, loading, playing, paused, error }

/// The app talks to this, never to just_audio directly, so widget tests can use a fake.
abstract class RadioPlayer {
  Stream<PlayerStatus> get statusStream;
  Stream<int?> get indexStream;
  Future<void> load(List<Station> queue, int index);
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> next();
  Future<void> previous();
  Future<void> setVolume(double v);
  Future<void> dispose();
}

/// Background-capable player: a notification with play/pause/next/previous,
/// lock-screen and headset controls come from just_audio_background.
class JustAudioRadioPlayer implements RadioPlayer {
  JustAudioRadioPlayer() {
    _subs.add(_player.playerStateStream.listen((s) {
      if (_errored && s.processingState == ProcessingState.idle) return;
      _errored = false;
      _status.add(_map(s));
    }));
    _subs.add(_player.playbackEventStream.listen((_) {}, onError: (Object e, StackTrace _) {
      lastError = '$e';
      _errored = true;
      _status.add(PlayerStatus.error);
    }));
  }

  final AudioPlayer _player = AudioPlayer(userAgent: 'skyband-android/1.0');

  /// For the on-device streaming test only.
  @visibleForTesting
  AudioPlayer get raw => _player;
  final _status = StreamController<PlayerStatus>.broadcast();
  final _subs = <StreamSubscription<Object?>>[];
  bool _errored = false;

  /// Last error from the platform player, for diagnostics.
  String? lastError;

  static PlayerStatus _map(PlayerState s) {
    switch (s.processingState) {
      case ProcessingState.idle:
        return PlayerStatus.idle;
      case ProcessingState.loading:
      case ProcessingState.buffering:
        return s.playing ? PlayerStatus.loading : PlayerStatus.paused;
      case ProcessingState.ready:
        return s.playing ? PlayerStatus.playing : PlayerStatus.paused;
      case ProcessingState.completed:
        return PlayerStatus.idle;
    }
  }

  static AudioSource _source(Station s) => AudioSource.uri(
        Uri.parse(s.url),
        tag: MediaItem(
          id: s.id,
          title: s.name,
          album: s.place.isEmpty ? 'skyband' : s.place,
          artist: s.quality,
          artUri: s.favicon.startsWith('https://') ? Uri.tryParse(s.favicon) : null,
        ),
      );

  @override
  Stream<PlayerStatus> get statusStream => _status.stream;

  @override
  Stream<int?> get indexStream => _player.currentIndexStream;

  @override
  Future<void> load(List<Station> queue, int index) async {
    _errored = false;
    _status.add(PlayerStatus.loading);
    try {
      // ignore: deprecated_member_use
      await _player.setAudioSource(ConcatenatingAudioSource(children: queue.map(_source).toList()), initialIndex: index);
    } catch (e) {
      lastError = '$e';
      _errored = true;
      _status.add(PlayerStatus.error);
    }
  }

  @override
  Future<void> play() async {
    _status.add(PlayerStatus.loading);
    unawaited(_player.play().catchError((Object _) {
      _errored = true;
      _status.add(PlayerStatus.error);
    }));
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> next() async {
    if (_player.hasNext) {
      _errored = false;
      await _player.seekToNext();
      await play();
    }
  }

  @override
  Future<void> previous() async {
    if (_player.hasPrevious) {
      _errored = false;
      await _player.seekToPrevious();
      await play();
    }
  }

  @override
  Future<void> setVolume(double v) => _player.setVolume(v.clamp(0, 1));

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _status.close();
    await _player.dispose();
  }
}
