import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:geolocator/geolocator.dart';
import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'app.dart';
import 'geo/astro.dart';
import 'services/album_art.dart';
import 'services/ambient.dart';
import 'services/art.dart';
import 'services/cast.dart';
import 'services/dj.dart';
import 'services/device.dart';
import 'services/error_log.dart';
import 'services/song.dart';
import 'services/stream_format.dart';
import 'services/media_session.dart';
import 'services/now_playing.dart';
import 'services/player.dart';
import 'services/radio_api.dart';
import 'services/store.dart';
import 'services/surfaces.dart';
import 'state/app_state.dart';
import 'ui/globe.dart';

const _auddToken = String.fromEnvironment('AUDD_TOKEN');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Keep uncaught errors (e.g. a refused foreground start) for Settings › Lock screen › Check.
  final previous = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (e, s) {
    ErrorLog.add(e);
    return previous?.call(e, s) ?? false;
  };
  tzdata.initializeTimeZones();
  markTimeZonesReady();
  await LandData.load();
  // Notification, lock screen, headset, Bluetooth and car controls.
  final handler = await AudioService.init(
    builder: SkybandAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'io.github.m4roon3d.skyband.nowplaying',
      androidNotificationChannelName: 'Now playing',
      androidNotificationChannelDescription: 'Now playing, with play, skip and save controls',
      androidNotificationIcon: 'drawable/ic_stat_skyband',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
      androidBrowsableRootExtras: SkybandAudioHandler.rootExtras,
    ),
  );
  final device = MethodChannelDeviceBridge();
  final store = await Store.open();
  final state = AppState(
    api: RadioBrowserApi(),
    player: JustAudioRadioPlayer(),
    store: store,
    locate: deviceLocation,
    ambient: AudioplayersMixer(),
    nowPlaying: NowPlayingClient(),
    device: device,
    sampler: StreamSampler(),
    formatProbe: StreamProbe(),
    artClient: AlbumArtClient(),
    linkClient: SongLinkClient(),
    deezerClient: DeezerClient(),
    caster: MethodChannelCaster(),
    djVoice: DjVoice(() => store.getString(AppState.geminiKeyPref) ?? ''),
    // A token can be built in at release time (GitHub secret AUDD_API_TOKEN) or set in Settings.
    recognizer: _auddToken.isEmpty ? null : AuddRecognizer(_auddToken),
  );
  handler.onCommand = state.handleRemote;
  handler.car = state;
  state.sessionReport = () {
    final s = handler.playbackState.value;
    return {
      'Session': 'playing ${s.playing}, ${s.processingState.name}, ${s.controls.length} buttons',
      'Session item': handler.mediaItem.value?.title ?? 'none',
    };
  };
  SurfaceSync(app: state, session: handler, device: device, art: CanvasArtMaker()).start();
  runApp(SkybandApp(state: state));
  // Background work that only matters on screen (captions) pauses when skyband isn't visible.
  AppLifecycleListener(onStateChange: (s) => state.setForeground(s == AppLifecycleState.resumed || s == AppLifecycleState.inactive));
  unawaited(state.init());
}

/// Device location for "Near me". A recent last-known fix answers at once; otherwise a fresh fix (up to
/// 10 s), falling back to an older last-known one. Location off or blocked opens the right settings screen and
/// throws a [LocationIssue] that says what to do.
Future<({double lat, double lng})?> deviceLocation() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    unawaited(Geolocator.openLocationSettings());
    throw const LocationIssue('Location is off. Turn it on, then tap Near me again.');
  }
  var perm = await Geolocator.checkPermission();
  if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
  if (perm == LocationPermission.deniedForever) {
    unawaited(Geolocator.openAppSettings());
    throw const LocationIssue('Allow location for skyband in Settings, then tap Near me again.');
  }
  if (perm == LocationPermission.denied) {
    throw const LocationIssue('skyband needs location permission for Near me. Tap the map to pick a place instead.');
  }
  Position? last;
  try {
    last = await Geolocator.getLastKnownPosition();
  } catch (_) {}
  if (last != null && DateTime.now().difference(last.timestamp) < const Duration(minutes: 30)) {
    return (lat: last.latitude, lng: last.longitude);
  }
  try {
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 10)),
    );
    return (lat: pos.latitude, lng: pos.longitude);
  } catch (_) {
    if (last != null) return (lat: last.latitude, lng: last.longitude);
    throw const LocationIssue('Couldn’t get a location fix. Try again near a window, or tap the map to pick a place.');
  }
}
