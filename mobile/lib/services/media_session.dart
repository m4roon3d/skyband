import 'dart:async';

import 'package:audio_service/audio_service.dart';

import '../models/station.dart';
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

/// A folder on the car screen.
class CarFolder {
  const CarFolder(this.id, this.title);
  final String id;
  final String title;
}

/// What Android Auto can browse, search and play: skyband's own lists (AppState in the app).
abstract class CarLibrary {
  Future<List<CarFolder>> carFolders();
  Future<List<Station>> carStations(String folder);
  Future<void> carPlay(String folder, String stationId);
  Future<List<Station>> carSearch(String query);

  /// Voice: "Play … on skyband". An empty query resumes the last station.
  Future<void> carPlaySearch(String query);

  /// For the car's "continue listening" on start.
  Station? get carLast;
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

  /// Station lists for Android Auto (set once AppState exists).
  CarLibrary? car;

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

  // ---------------------------------------------------------------- Android Auto
  /// The car's settings for skyband's browse tree: lists, with search.
  static const rootExtras = <String, dynamic>{
    'android.media.browse.SEARCH_SUPPORTED': true,
    AndroidContentStyle.supportedKey: true,
    AndroidContentStyle.browsableHintKey: AndroidContentStyle.listItemHintValue,
    AndroidContentStyle.playableHintKey: AndroidContentStyle.listItemHintValue,
  };

  static MediaItem folderItem(CarFolder f) => MediaItem(id: f.id, title: f.title, playable: false);

  /// "folder/stationId", so playing from a list queues that list.
  static MediaItem stationItem(String folder, Station s) => MediaItem(
        id: '$folder/${s.id}',
        title: s.name,
        artist: s.place.isEmpty ? null : s.place,
        artUri: s.favicon.startsWith('https://') ? Uri.tryParse(s.favicon) : null,
        playable: true,
        isLive: true,
      );

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async {
    final c = car;
    if (c == null) return const [];
    if (parentMediaId == AudioService.recentRootId) {
      final last = c.carLast;
      return last == null ? const [] : [stationItem('recent', last)];
    }
    if (parentMediaId == AudioService.browsableRootId) return [for (final f in await c.carFolders()) folderItem(f)];
    return [for (final s in (await c.carStations(parentMediaId)).take(80)) stationItem(parentMediaId, s)];
  }

  @override
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]) async {
    final i = mediaId.indexOf('/');
    if (i <= 0) return;
    await car?.carPlay(mediaId.substring(0, i), mediaId.substring(i + 1));
  }

  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) async => car?.carPlaySearch(query);

  @override
  Future<List<MediaItem>> search(String query, [Map<String, dynamic>? extras]) async {
    final c = car;
    if (c == null) return const [];
    return [for (final s in await c.carSearch(query)) stationItem('search', s)];
  }

  /// Swiping skyband away from recents stops it, playing or not: closing the app should mean silence.
  /// (Android Auto, a widget tap or a headset button can start it again.)
  @override
  Future<void> onTaskRemoved() async {
    await _send('quit');
    await super.stop();
  }
}
