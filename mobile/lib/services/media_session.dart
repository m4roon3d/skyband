import 'dart:async';

import 'package:audio_service/audio_service.dart';

import 'player.dart';

/// What the lock screen, notification and car/Bluetooth displays show.
class SessionInfo {
  const SessionInfo({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.status,
    required this.favorite,
    this.artUri,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final PlayerStatus status;
  final bool favorite;
  final Uri? artUri;

  String get key => '$id|$title|$artist|$album|${status.name}|$favorite|$artUri';
}

/// Receives the now-playing picture. [SkybandAudioHandler] in the app, a fake in tests.
abstract class SessionSink {
  void publish(SessionInfo? info);
}

/// The media session behind the notification, lock screen, headset buttons, Bluetooth and car displays.
///
/// It doesn't own the player: every button is passed to [onCommand] (AppState.handleRemote), so the
/// lock screen behaves exactly like the in-app buttons (auto-skip, reconnects, World Tour, stats).
class SkybandAudioHandler extends BaseAudioHandler implements SessionSink {
  SkybandAudioHandler();

  /// Set once AppState exists.
  Future<void> Function(String command)? onCommand;

  Future<void> _send(String c) async => onCommand?.call(c);

  static const _favOn = 'drawable/ic_lock_heart';
  static const _favOff = 'drawable/ic_lock_heart_outline';

  static MediaControl _favorite(bool on) =>
      MediaControl.custom(androidIcon: on ? _favOn : _favOff, label: on ? 'Saved' : 'Save', name: 'favorite');

  @override
  void publish(SessionInfo? info) {
    if (info == null) {
      mediaItem.add(null);
      playbackState.add(PlaybackState());
      return;
    }
    mediaItem.add(MediaItem(
      id: info.id,
      title: info.title,
      artist: info.artist,
      album: info.album,
      artUri: info.artUri,
      isLive: true,
    ));
    final playing = info.status == PlayerStatus.playing || info.status == PlayerStatus.loading;
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
        _favorite(info.favorite),
        MediaControl.stop,
      ],
      androidCompactActionIndices: const [0, 1, 2],
      systemActions: const {MediaAction.playPause, MediaAction.skipToNext, MediaAction.skipToPrevious, MediaAction.stop},
      processingState: switch (info.status) {
        PlayerStatus.idle => AudioProcessingState.idle,
        PlayerStatus.loading => AudioProcessingState.buffering,
        PlayerStatus.playing || PlayerStatus.paused || PlayerStatus.error => AudioProcessingState.ready,
      },
      playing: playing,
    ));
  }

  @override
  Future<void> play() => _send('play');

  @override
  Future<void> pause() => _send('pause');

  @override
  Future<void> stop() async {
    await _send('stop');
    await super.stop();
  }

  @override
  Future<void> skipToNext() => _send('next');

  @override
  Future<void> skipToPrevious() => _send('previous');

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (name == 'favorite') await _send('favorite');
  }

  /// Swiping skyband away from recents while paused ends the session cleanly.
  @override
  Future<void> onTaskRemoved() async {
    if (playbackState.value.playing) return;
    await stop();
  }
}
