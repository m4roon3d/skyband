// Temporary probe: plays a real station through the full app (UI, media session, widget sync) for a
// few minutes while the workflow samples CPU per thread.
import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:skyband/app.dart';
import 'package:skyband/data/catalogue.dart';
import 'package:skyband/services/album_art.dart';
import 'package:skyband/services/art.dart';
import 'package:skyband/services/device.dart';
import 'package:skyband/services/media_session.dart';
import 'package:skyband/services/now_playing.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/radio_api.dart';
import 'package:skyband/services/song.dart';
import 'package:skyband/services/store.dart';
import 'package:skyband/services/stream_format.dart';
import 'package:skyband/services/surfaces.dart';
import 'package:skyband/state/app_state.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('heat probe', (tester) async {
    final t0 = DateTime.now();
    void log(String m) => debugPrint('SB|HEAT|${DateTime.now().difference(t0).inSeconds}s|$m');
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
    final device = MethodChannelDeviceBridge();
    final state = AppState(
      api: RadioBrowserApi(),
      player: JustAudioRadioPlayer(),
      store: await Store.open(),
      device: device,
      nowPlaying: NowPlayingClient(),
      sampler: StreamSampler(),
      formatProbe: StreamProbe(),
      artClient: AlbumArtClient(),
      linkClient: SongLinkClient(),
      deezerClient: DeezerClient(),
    );
    handler.onCommand = state.handleRemote;
    handler.car = state;
    SurfaceSync(app: state, session: handler, device: device, art: CanvasArtMaker()).start();
    await tester.pumpWidget(SkybandApp(state: state));
    await state.init();
    final station = featuredStations.firstWhere((s) => s.id == 'featured-soma-groove');
    await state.playFrom([station], station);
    for (var i = 0; i < 30 && state.status != PlayerStatus.playing; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    log('status=${state.status.name}');
    log('READY');
    var builds = 0;
    state.addListener(() => builds++);
    for (var i = 0; i < 9; i++) {
      await Future<void>.delayed(const Duration(seconds: 30));
      log('notifies=$builds status=${state.status.name} song=${state.song?.display}');
    }
    log('DONE');
    await state.handleRemote('stop');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
