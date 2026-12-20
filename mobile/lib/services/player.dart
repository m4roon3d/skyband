import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:just_audio/just_audio.dart';

import '../models/station.dart';
import 'live_buffer.dart';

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

  /// Rewind state for the playing station (null when it can't be rewound).
  RewindInfo? get rewind;

  /// Plays from [behind] the live edge (zero: back to live).
  Future<void> seekBehindLive(Duration behind);

  /// Keep the last minutes of supported streams in memory so they can be rewound.
  set rewindEnabled(bool v);

  /// The last [length] of what you've heard (from the rewind memory), for "What did I miss?". Null when the
  /// station isn't in memory or less than [minimum] has been heard.
  RecentAudio? recentAudio(Duration length, {int maxBytes, Duration minimum});
}

class RecentAudio {
  const RecentAudio(this.bytes, this.mime, this.length);
  final Uint8List bytes;
  final String mime;
  final Duration length;
}

/// How far back the playing station can go, and how far behind live it is.
class RewindInfo {
  const RewindInfo({required this.available, required this.behind});
  final Duration available;
  final Duration behind;
  bool get isLive => behind.inSeconds < 3;
}

/// The audio engine. The notification, lock-screen, headset and home-screen widget controls
/// come from [SkybandAudioHandler] (audio_service), which mirrors AppState rather than this class.
class JustAudioRadioPlayer implements RadioPlayer {
  JustAudioRadioPlayer() {
    _hub.onTitle = (st, t) {
      if (_queue.length > _at && _queue[_at].id == st.id) _title.add(t);
    };
    _subs.add(_player.playerStateStream.listen((s) {
      if (_errored && s.processingState == ProcessingState.idle) return;
      _errored = false;
      _emit(_map(s));
    }));
    _subs.add(_player.icyMetadataStream.listen((m) => _title.add(m?.info?.title)));
    _subs.add(_player.currentIndexStream.listen((i) {
      if (_holdIndex) return;
      if (i != null && i != _at) {
        _at = i;
        _behind = Duration.zero;
        _pausedAt = null;
      }
      _index.add(i);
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
      // The rewind path couldn't read this station (some servers only talk to the system player):
      // play it the normal way instead, before reporting anything.
      if (_queue.length > _at && _tapped(_queue[_at]) && _direct.add(_queue[_at].id)) {
        unawaited(_reload(Duration.zero));
        return;
      }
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

  final LiveHub _hub = LiveHub();
  List<Station> _queue = const [];
  int _at = 0;
  final Set<String> _direct = {};
  bool _rewindOn = true;
  Duration _behind = Duration.zero;
  DateTime? _pausedAt;
  Timer? _idle;

  @override
  set rewindEnabled(bool v) {
    if (v == _rewindOn) return;
    _rewindOn = v;
    if (!v) _hub.closeAll();
  }

  bool _tapped(Station s) => _rewindOn && !_direct.contains(s.id) && rewindEligible(s);

  AudioSource _source(Station s, {Duration behind = Duration.zero}) =>
      _tapped(s) ? LiveTapSource(s, _hub, behind: behind) : AudioSource.uri(Uri.parse(s.url), tag: s.id);

  @override
  RewindInfo? get rewind {
    if (_queue.length <= _at) return null;
    final f = _hub.feedOf(_queue[_at]);
    if (f == null || !f.rewindable) return null;
    final avail = f.available;
    var b = _behind + (_pausedAt == null ? Duration.zero : DateTime.now().difference(_pausedAt!));
    if (b > avail) b = avail;
    return RewindInfo(available: avail, behind: b);
  }

  @override
  RecentAudio? recentAudio(Duration length, {int maxBytes = 9 * 1024 * 1024, Duration minimum = const Duration(seconds: 20)}) {
    if (_queue.length <= _at) return null;
    final f = _hub.feedOf(_queue[_at]);
    if (f == null || !f.rewindable) return null;
    final behind = rewind?.behind ?? Duration.zero;
    final end = f.offsetBehind(behind);
    var start = f.offsetBehind(behind + length);
    if (end - start > maxBytes) start = end - maxBytes;
    if (end - start < minimum.inMilliseconds * f.bytesPerSecond / 1000) return null;
    final bytes = f.readRange(start, end);
    final mime = f.contentType.toLowerCase().contains('aac') ? 'audio/aac' : 'audio/mp3';
    return RecentAudio(bytes, mime, Duration(milliseconds: bytes.length * 1000 ~/ f.bytesPerSecond));
  }

  @override
  Future<void> seekBehindLive(Duration behind) async {
    final info = rewind;
    if (info == null) return;
    var b = behind < Duration.zero ? Duration.zero : behind;
    if (b > info.available) b = info.available;
    await _reload(b);
  }

  /// Rebuilds the queue with the current station starting [behind] live, and plays.
  Future<void> _reload(Duration behind) async {
    if (_queue.length <= _at) return;
    _holdIndex = true;
    _errored = false;
    _emit(PlayerStatus.loading);
    final children = [for (var i = 0; i < _queue.length; i++) i == _at ? _source(_queue[i], behind: behind) : _source(_queue[i])];
    try {
      // ignore: deprecated_member_use
      await _player.setAudioSource(ConcatenatingAudioSource(children: children), initialIndex: _at);
      _behind = behind;
      _pausedAt = null;
    } catch (e) {
      lastError = '$e';
    }
    _holdIndex = false;
    _index.add(_at);
    unawaited(play());
  }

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
    _queue = List.of(queue);
    _at = index;
    _behind = Duration.zero;
    _pausedAt = null;
    _idle?.cancel();
    if (queue.length > index && _hub.feedOf(queue[index]) == null) _hub.closeAll();
    try {
      // ignore: deprecated_member_use
      await _player.setAudioSource(ConcatenatingAudioSource(children: [for (final s in queue) _source(s)]), initialIndex: index);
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
    _idle?.cancel();
    final p = _pausedAt;
    if (p != null) {
      _pausedAt = null;
      if (_queue.length > _at && _hub.feedOf(_queue[_at]) == null && _tapped(_queue[_at])) {
        // Paused so long the memory was let go: start again at live.
        await _reload(Duration.zero);
        return;
      }
      _behind += DateTime.now().difference(p);
    }
    // No synthetic "loading" here: the engine reports loading/buffering/ready itself.
    unawaited(_player.play().catchError((Object e) {
      lastError = '$e';
      _errored = true;
      _emit(PlayerStatus.error);
    }));
  }

  /// Pausing keeps recording (so play carries on from where you paused), up to the length of the memory.
  @override
  Future<void> pause() async {
    _pausedAt ??= DateTime.now();
    _idle?.cancel();
    _idle = Timer(const Duration(minutes: 15), _hub.closeAll);
    await _player.pause();
  }

  @override
  Future<void> stop() async {
    _idle?.cancel();
    _pausedAt = null;
    _behind = Duration.zero;
    _hub.closeAll();
    await _player.stop();
  }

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
    _idle?.cancel();
    _hub.closeAll();
    for (final s in _subs) {
      await s.cancel();
    }
    await _status.close();
    await _index.close();
    await _player.dispose();
  }
}
