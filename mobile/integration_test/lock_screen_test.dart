// On-device probe for lock-screen controls. Plays a real station through the same wiring as main.dart
// (audio_service handler + SurfaceSync) and holds playback while the workflow asks Android, via
// `dumpsys media_session` and `dumpsys notification`, whether skyband's session and notification exist.
import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:skyband/data/catalogue.dart';
import 'package:skyband/services/art.dart';
import 'package:skyband/services/device.dart';
import 'package:skyband/services/media_session.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/radio_api.dart';
import 'package:skyband/services/store.dart';
import 'package:skyband/services/surfaces.dart';
import 'package:skyband/state/app_state.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('playback posts a media session and notification', (tester) async {
    final t0 = DateTime.now();
    void log(String m) => debugPrint('SB|LOCK|${DateTime.now().difference(t0).inSeconds}s|$m');

    final handler = await AudioService.init(
      builder: SkybandAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'io.github.m4roon3d.skyband.nowplaying',
        androidNotificationChannelName: 'skyband playback',
        androidNotificationIcon: 'drawable/ic_stat_skyband',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    );
    handler.playbackState.listen((s) => log('session playing=${s.playing} state=${s.processingState.name} controls=${s.controls.length}'));
    handler.mediaItem.listen((m) => log('item ${m?.title} / ${m?.artist} art=${m?.artUri}'));

    final device = MethodChannelDeviceBridge();
    log('notificationsEnabled=${await device.notificationsEnabled()}');
    final state = AppState(api: RadioBrowserApi(), player: JustAudioRadioPlayer(), store: await Store.open(), device: device);
    handler.onCommand = state.handleRemote;
    await state.init();
    SurfaceSync(app: state, session: handler, device: device, art: CanvasArtMaker()).start();

    final station = featuredStations.firstWhere((s) => s.id == 'featured-soma-groove');
    await state.playFrom([station], station);
    for (var i = 0; i < 30 && state.status != PlayerStatus.playing; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    log('status=${state.status.name}');
    expect(state.status, PlayerStatus.playing);
    log('READY1'); // workflow dumps media_session + notification here (no permission granted)

    await Future<void>.delayed(const Duration(seconds: 35));
    // The workflow grants POST_NOTIFICATIONS meanwhile; re-post by pausing and playing.
    log('notificationsEnabled=${await device.notificationsEnabled()}');
    await state.handleRemote('pause');
    await Future<void>.delayed(const Duration(seconds: 3));
    await state.handleRemote('play');
    for (var i = 0; i < 20 && state.status != PlayerStatus.playing; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    log('status=${state.status.name}');
    log('READY2'); // workflow dumps again (permission granted)
    await Future<void>.delayed(const Duration(seconds: 35));
    log('DONE');
    await state.handleRemote('stop');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
