// On-device check that real radio streams start and KEEP playing (runs on an Android emulator in CI).
// Prints a timeline (SB| lines) of what the player reports, so stalls and skips can be diagnosed.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:skyband/data/catalogue.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/radio_api.dart';
import 'package:skyband/services/store.dart';
import 'package:skyband/state/app_state.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late JustAudioRadioPlayer player;

  setUpAll(() async {
    await JustAudioBackground.init(androidNotificationChannelId: 'io.github.m4roon3d.skyband.test', androidNotificationChannelName: 'test');
    player = JustAudioRadioPlayer();
  });

  Future<Map<String, Object>> listen(Station s, {int seconds = 40}) async {
    final t0 = DateTime.now();
    String t() => (DateTime.now().difference(t0).inMilliseconds / 1000).toStringAsFixed(1);
    final statuses = <String>[];
    final subs = <StreamSubscription<Object?>>[
      player.statusStream.listen((e) => statuses.add('${t()}:${e.name}')),
      player.raw.playerStateStream.listen((e) => print('SB|${s.name}|${t()}|raw ${e.processingState.name} playing=${e.playing}')),
      player.raw.playbackEventStream.listen((_) {}, onError: (Object e, StackTrace _) => print('SB|${s.name}|${t()}|ERROR $e')),
    ];
    await player.load([s], 0);
    await player.play();
    Duration? firstAudio;
    var lastPos = Duration.zero, stuckFor = 0, maxStuck = 0;
    for (var i = 0; i < seconds; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      final pos = player.raw.position;
      if (pos > Duration.zero && firstAudio == null) firstAudio = DateTime.now().difference(t0);
      if (pos == lastPos && firstAudio != null) {
        stuckFor++;
        if (stuckFor > maxStuck) maxStuck = stuckFor;
      } else {
        stuckFor = 0;
      }
      lastPos = pos;
      if (i % 5 == 4) print('SB|${s.name}|${t()}|pos=${pos.inMilliseconds}ms buffered=${player.raw.bufferedPosition.inMilliseconds}ms state=${player.raw.processingState.name}');
    }
    await player.stop();
    for (final x in subs) {
      await x.cancel();
    }
    print('SB|${s.name}|statuses ${statuses.join(' ')}');
    print('SB|${s.name}|lastError ${player.lastError}');
    print('SB|${s.name}|RESULT firstAudio=${firstAudio?.inMilliseconds}ms finalPos=${lastPos.inSeconds}s maxStuck=${maxStuck}s');
    return {'firstAudio': firstAudio?.inMilliseconds ?? -1, 'pos': lastPos.inSeconds, 'maxStuck': maxStuck, 'statuses': statuses};
  }

  testWidgets('probe: one stream, loaded the simplest ways', (tester) async {
    await tester.runAsync(() async {
      final raw = player.raw;
      raw.playbackEventStream.listen((e) => print('SB|probe|event ${e.processingState.name} err=${e.errorCode} ${e.errorMessage}'), onError: (Object e) => print('SB|probe|ERROR $e'));
      for (final url in ['https://ice1.somafm.com/groovesalad-128-mp3', 'https://stream.radioparadise.com/aac-128']) {
        for (final mode in ['single', 'playlist']) {
          final src = AudioSource.uri(Uri.parse(url), tag: MediaItem(id: '$mode$url', title: 'probe'));
          try {
            if (mode == 'single') {
              await raw.setAudioSource(src);
            } else {
              // ignore: deprecated_member_use
              await raw.setAudioSource(ConcatenatingAudioSource(children: [src]), initialIndex: 0);
            }
            print('SB|probe|$mode $url loaded, duration=${raw.duration}');
          } catch (e) {
            print('SB|probe|$mode $url LOAD FAILED: $e');
          }
          unawaited(raw.play());
          await Future<void>.delayed(const Duration(seconds: 12));
          print('SB|probe|$mode $url after 12s state=${raw.processingState.name} playing=${raw.playing} pos=${raw.position.inMilliseconds}ms');
          await raw.stop();
        }
      }
    });
  });

  testWidgets('featured streams start and keep playing', (tester) async {
    final picks = featuredStations.where((s) => ['featured-soma-groove', 'featured-rp-main', 'featured-bbc-ws', 'featured-kexp', 'featured-fip'].contains(s.id)).toList();
    final results = <String, Map<String, Object>>{};
    await tester.runAsync(() async {
      for (final s in picks) {
        results[s.name] = await listen(s);
      }
    });
    for (final e in results.entries) {
      print('SB|SUMMARY ${e.key} ${e.value}');
    }
    final good = results.values.where((r) => (r['pos'] as int) >= 30).length;
    expect(good, greaterThanOrEqualTo(3), reason: 'most featured streams should play ~40 s straight');
  });

  testWidgets('AIR (HLS) streams start and keep playing', (tester) async {
    await tester.runAsync(() async {
      final air = await RadioBrowserApi().airStations();
      print('SB|AIR found ${air.length}: ${air.take(6).map((s) => '${s.name} [${s.codec}] ${s.url}').join(' | ')}');
      for (final s in air.take(3)) {
        await listen(s, seconds: 30);
      }
    });
  });

  testWidgets('the app does not skip a working station', (tester) async {
    await tester.runAsync(() async {
      final state = AppState(api: RadioBrowserApi(), player: player, store: await Store.open());
      final list = featuredStations.take(6).toList();
      await state.playFrom(list, list.first);
      final seen = <String>[];
      for (var i = 0; i < 45; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        final m = state.takeMessage();
        if (m != null) seen.add('${i}s: $m');
      }
      print('SB|APP current=${state.current?.name} status=${state.status.name} failed=${state.failed} toasts=$seen');
      expect(state.current, list.first, reason: 'should still be on the first station: $seen');
      expect(state.failed, isEmpty);
      await player.stop();
    });
  });
}
