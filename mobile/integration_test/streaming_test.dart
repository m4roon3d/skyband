// On-device check that real radio streams start and KEEP playing (runs on an Android emulator in CI).
// Prints a timeline (SB| lines) of what the player reports, so stalls and skips can be diagnosed.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:skyband/data/catalogue.dart';
import 'package:skyband/models/place.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/radio_api.dart';
import 'package:skyband/services/store.dart';
import 'package:skyband/state/app_state.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late JustAudioRadioPlayer player;

  setUpAll(() async {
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
          final src = AudioSource.uri(Uri.parse(url), tag: '$mode$url');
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

  testWidgets('rewind: the memory fills, going back 20 s keeps playing, and Go live returns', (tester) async {
    final s = featuredStations.firstWhere((x) => x.id == 'featured-soma-groove');
    await tester.runAsync(() async {
      await player.load([s], 0);
      await player.play();
      await Future<void>.delayed(const Duration(seconds: 30));
      final r1 = player.rewind;
      print('SB|REWIND after 30s: available=${r1?.available.inSeconds}s behind=${r1?.behind.inSeconds}s pos=${player.raw.position.inSeconds}s lastError=${player.lastError}');
      expect(r1, isNotNull, reason: 'SomaFM MP3 should go through the rewind memory');
      expect(r1!.available.inSeconds, greaterThanOrEqualTo(20));
      await player.seekBehindLive(const Duration(seconds: 20));
      await Future<void>.delayed(const Duration(seconds: 12));
      final r2 = player.rewind;
      final pos = player.raw.position;
      print('SB|REWIND after going back: behind=${r2?.behind.inSeconds}s state=${player.raw.processingState.name} playing=${player.raw.playing} pos=${pos.inSeconds}s');
      expect(player.raw.playing, isTrue);
      expect(pos.inSeconds, greaterThanOrEqualTo(5), reason: 'kept playing from the memory');
      expect(r2!.isLive, isFalse);
      await player.pause();
      await Future<void>.delayed(const Duration(seconds: 5));
      await player.play();
      await Future<void>.delayed(const Duration(seconds: 3));
      print('SB|REWIND after 5s pause: behind=${player.rewind?.behind.inSeconds}s');
      expect(player.rewind!.behind.inSeconds, greaterThanOrEqualTo(24));
      await player.seekBehindLive(Duration.zero);
      await Future<void>.delayed(const Duration(seconds: 8));
      print('SB|REWIND live again: behind=${player.rewind?.behind.inSeconds}s playing=${player.raw.playing} pos=${player.raw.position.inSeconds}s');
      expect(player.rewind!.isLive, isTrue);
      expect(player.raw.playing, isTrue);
      await player.stop();
    });
  });

  testWidgets('AIR (HLS) streams start and keep playing', (tester) async {
    await tester.runAsync(() async {
      final air = await RadioBrowserApi().airStations();
      print('SB|AIR found ${air.length}: ${air.take(6).map((s) => '${s.name} [${s.codec}] ${s.url}').join(' | ')}');
      for (final s in air.take(4)) {
        try {
          final r = await http.get(Uri.parse(s.url), headers: {'User-Agent': 'skyband-android/1.0'}).timeout(const Duration(seconds: 10));
          print('SB|AIR http ${s.name} -> ${r.statusCode} ${r.headers['content-type']} ${String.fromCharCodes(r.bodyBytes.take(120)).replaceAll('\n', ' ')}');
          // Follow master → media playlist → first audio segment.
          var url = Uri.parse(s.url);
          var body = r.body;
          for (var hop = 0; hop < 3; hop++) {
            final next = body.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty && !l.startsWith('#'), orElse: () => '');
            if (next.isEmpty) break;
            url = url.resolve(next);
            final rr = await http.get(url, headers: {'User-Agent': 'skyband-android/1.0'}).timeout(const Duration(seconds: 10));
            print('SB|AIR hop$hop ${s.name} $url -> ${rr.statusCode} ${rr.headers['content-type']} ${rr.bodyBytes.length}B');
            if (!(rr.headers['content-type'] ?? '').contains('mpegurl') && !next.endsWith('.m3u8')) break;
            body = rr.body;
          }
        } catch (e) {
          print('SB|AIR http ${s.name} -> FAILED $e');
        }
      }
      var ok = 0, tried = 0;
      for (final s in air.take(10)) {
        tried++;
        final r = await listen(s, seconds: 15);
        if ((r['pos'] as int) >= 8) ok++;
        print('SB|AIRPLAY ${s.name} ${(r['pos'] as int) >= 8 ? 'PLAYS' : 'DEAD'} ${s.url}');
      }
      print('SB|AIRPLAY $ok of $tried AIR stations played');
      // HLS from outside India, to tell geo-blocking apart from a player problem.
      final raw = await RadioBrowserApi().rawSearch({'hls': 'true', 'limit': '40'});
      final hls = RadioBrowserApi.toStations(raw).where((x) => x.isHls && x.countryCode != 'IN').take(3).toList();
      print('SB|HLS picks ${hls.map((x) => '${x.name} ${x.countryCode} ${x.url}').join(' | ')}');
      for (final s in hls) {
        await listen(s, seconds: 25);
      }
    });
  });

  testWidgets('plain-http streams play, and local scopes find many more stations', (tester) async {
    await tester.runAsync(() async {
      final api = RadioBrowserApi();
      for (final name in ['KISSTORY', '98.8 Kiss FM', 'Radio Kiss Kiss']) {
        final hits = RadioBrowserApi.toStations(await api.rawSearch({'name': name, 'limit': '10'})).where((x) => x.url.startsWith('http://')).toList();
        if (hits.isEmpty) {
          print('SB|HTTP $name: no http entry found');
          continue;
        }
        final r = await listen(hits.first, seconds: 15);
        print('SB|HTTP ${hits.first.name} ${(r['pos'] as int) >= 8 ? 'PLAYS' : 'DEAD'} ${hits.first.url}');
      }
      for (final c in ['Bengaluru', 'London', 'Berlin', 'Dubai', 'Rome']) {
        final place = anchorPlaces.where((p) => p.city == c).firstOrNull;
        if (place == null) continue;
        for (final sc in Scope.values) {
          final n = (await api.stationsFor(place, sc)).length;
          print('SB|COUNT $c ${sc.name} $n');
        }
        final names = (await api.stationsFor(place, Scope.city)).map((x) => x.name).where((n) => RegExp('kiss|virgin|rainbow|indigo|radio city|mirchi', caseSensitive: false).hasMatch(n)).take(8).join(' | ');
        print('SB|FOUND $c city: $names');
      }
    });
  });

  testWidgets('the app does not skip a working station', (tester) async {
    await tester.runAsync(() async {
      final state = AppState(api: RadioBrowserApi(), player: player, store: await Store.open());
      final list = featuredStations.take(6).toList();
      await state.playFrom(list, list.first);
      final seen = <String>[];
      final t0 = DateTime.now();
      final subs = [
        player.statusStream.listen((e) => print('SB|APPT ${DateTime.now().difference(t0).inMilliseconds}ms status ${e.name}')),
        player.raw.playerStateStream.listen((e) => print('SB|APPT ${DateTime.now().difference(t0).inMilliseconds}ms raw ${e.processingState.name} playing=${e.playing} idx=${player.raw.currentIndex}')),
        player.raw.positionDiscontinuityStream.listen((d) => print('SB|APPT ${DateTime.now().difference(t0).inMilliseconds}ms discontinuity ${d.reason.name}')),
      ];
      for (var i = 0; i < 45; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        final m = state.takeMessage();
        if (m != null) seen.add('${i}s: $m');
      }
      for (final x in subs) {
        await x.cancel();
      }
      print('SB|APP current=${state.current?.name} status=${state.status.name} failed=${state.failed} toasts=$seen');
      expect(state.current, list.first, reason: 'should still be on the first station: $seen');
      expect(state.failed, isEmpty);
      await player.stop();
    });
  });
}
