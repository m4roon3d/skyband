import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:just_audio/just_audio.dart';

import '../models/station.dart';

enum PlayerStatus { idle, loading, playing, paused, error }

/// The app talks to this, never to just_audio directly, so widget tests can use a fake.
abstract class RadioPlayer {
  Stream<PlayerStatus> get statusStream;
  Stream<int?> get indexStream;

  /// The song title the station puts in its stream (ICY "StreamTitle"), raw. Many stations send one.
  Stream<String?> get titleStream;

  /// What the audio engine is doing right now (not the last event): used to double-check before skipping.
  PlayerStatus get currentStatus;
  Future<void> load(List<Station> queue, int index);
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> next();
  Future<void> previous();
  Future<void> setVolume(double v);
  Future<void> dispose();
}

/// The audio engine. The notification, lock-screen, headset and home-screen widget controls
/// come from [SkybandAudioHandler] (audio_service), which mirrors AppState rather than this class.
class JustAudioRadioPlayer implements RadioPlayer {
  JustAudioRadioPlayer() {
    _subs.add(_player.playerStateStream.listen((s) {
      if (_errored && s.processingState == ProcessingState.idle) return;
      _errored = false;
      _emit(_map(s));
    }));
    _subs.add(_player.icyMetadataStream.listen((m) => _title.add(m?.info?.title)));
    _subs.add(_player.currentIndexStream.listen((i) {
      if (!_holdIndex) _index.add(i);
    }));
    // A live stream "ending" (server closed the connection) must not roll on to the next station:
    // go back and reconnect to the same one.
    _subs.add(_player.positionDiscontinuityStream.listen((d) {
      if (d.reason != PositionDiscontinuityReason.autoAdvance) return;
      final back = d.previousEvent.currentIndex;
      if (back != null) unawaited(_reconnectTo(back));
    }));
    _subs.add(_player.processingStateStream.listen((st) {
      if (st == ProcessingState.completed && _player.playing) {
        final i = _player.currentIndex;
        if (i != null) unawaited(_reconnectTo(i));
      }
    }));
    _subs.add(_player.playbackEventStream.listen((_) {}, onError: (Object e, StackTrace _) {
      lastError = '$e';
      _errored = true;
      _emit(PlayerStatus.error);
    }));
  }

  PlayerStatus _last = PlayerStatus.idle;

  /// Status always reflects the engine; repeats are dropped so the app never sees a stray "loading".
  void _emit(PlayerStatus s) {
    if (s == _last) return;
    _last = s;
    _status.add(s);
  }

  @override
  PlayerStatus get currentStatus => _errored ? PlayerStatus.error : _map(_player.playerState);

  // useProxyForRequestHeaders: false — otherwise just_audio routes every stream through a local
  // plain-HTTP proxy to add the User-Agent, which Android's cleartext rules block ("Source error").
  // ExoPlayer sends the header itself.
  final AudioPlayer _player = AudioPlayer(userAgent: 'skyband-android/1.0', useProxyForRequestHeaders: false);

  /// For the on-device streaming test only.
  @visibleForTesting
  AudioPlayer get raw => _player;
  final _status = StreamController<PlayerStatus>.broadcast();
  final _title = StreamController<String?>.broadcast();

  @override
  Stream<String?> get titleStream => _title.stream;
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

  static AudioSource _source(Station s) => AudioSource.uri(Uri.parse(s.url), tag: s.id);

  @override
  Stream<PlayerStatus> get statusStream => _status.stream;

  final _index = StreamController<int?>.broadcast();
  bool _holdIndex = false;

  @override
  Stream<int?> get indexStream => _index.stream;

  @override
  Future<void> load(List<Station> queue, int index) async {
    _errored = false;
    _emit(PlayerStatus.loading);
    try {
      // ignore: deprecated_member_use
      await _player.setAudioSource(ConcatenatingAudioSource(children: queue.map(_source).toList()), initialIndex: index);
    } catch (e) {
      lastError = '$e';
      _errored = true;
      _emit(PlayerStatus.error);
    }
  }

  Future<void> _reconnectTo(int index) async {
    _holdIndex = true;
    _emit(PlayerStatus.loading);
    try {
      await _player.seek(Duration.zero, index: index);
    } catch (_) {/* reported through the error stream */}
    _holdIndex = false;
    _index.add(index);
    unawaited(_player.play().catchError((Object _) {}));
  }

  @override
  Future<void> play() async {
    // No synthetic "loading" here: the engine reports loading/buffering/ready itself.
    unawaited(_player.play().catchError((Object e) {
      lastError = '$e';
      _errored = true;
      _emit(PlayerStatus.error);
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
    await _index.close();
    await _player.dispose();
  }
}
