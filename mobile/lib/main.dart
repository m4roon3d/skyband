import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'services/player.dart';
import 'services/radio_api.dart';
import 'services/store.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'io.github.m4roon3d.skyband.playback',
    androidNotificationChannelName: 'skyband playback',
    androidNotificationOngoing: true,
  );
  final state = AppState(
    api: RadioBrowserApi(),
    player: JustAudioRadioPlayer(),
    store: await Store.open(),
    locate: deviceLocation,
  );
  runApp(SkybandApp(state: state));
  unawaited(state.init());
}

/// Coarse device location for "Near me". Returns null when off or refused.
Future<({double lat, double lng})?> deviceLocation() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 15)),
    );
    return (lat: pos.latitude, lng: pos.longitude);
  } catch (_) {
    return null;
  }
}
