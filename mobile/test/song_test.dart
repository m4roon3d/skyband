import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/song.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

class FakeSampler extends StreamSampler {
  int calls = 0;
  @override
  Future<Uint8List> sample(Station s, {int seconds = 10}) async {
    calls++;
    return Uint8List(20000);
  }
}

class FakeRecognizer implements SongRecognizer {
  FakeRecognizer(this.result, {this.error});
  Song? result;
  RecognizeException? error;
  @override
  String get name => 'fake';
  @override
  Future<Song?> identify(Uint8List audio) async {
    if (error != null) throw error!;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final radio = st('r', name: 'Radio Mirchi');

  group('stream titles', () {
    test('keeps real songs and drops junk', () {
      expect(cleanStreamTitle('  Arijit Singh - Tum Hi Ho ', radio), 'Arijit Singh - Tum Hi Ho');
      expect(cleanStreamTitle("'Daft Punk - Get Lucky'", radio), 'Daft Punk - Get Lucky');
      for (final junk in [null, '', ' - ', 'Radio Mirchi', 'RADIO MIRCHI 98.3', 'www.radiomirchi.com', 'https://x.fm/ad', 'Unknown', 'Advert - Break', 'Live Stream']) {
        expect(cleanStreamTitle(junk, radio), isNull, reason: '$junk');
      }
    });

    test('artist and title are split on common separators', () {
      expect(Song.parse('Geese - Taxes').artist, 'Geese');
      expect(Song.parse('Geese – Taxes').title, 'Taxes');
      expect(Song.parse('Taxes by Geese').artist, 'Geese');
      expect(Song.parse('Just a title').artist, '');
      expect(Song.parse('Geese - Taxes').display, 'Geese — Taxes');
    });

    test('links search every service, and prefer direct links from recognition', () {
      final l = songLinks(Song.parse('Geese - Taxes'));
      expect(l.map((x) => x.id), ['spotify', 'ytmusic', 'apple', 'jiosaavn', 'youtube']);
      expect(l.first.url.toString(), 'https://open.spotify.com/search/Geese%20Taxes');
      final d = songLinks(const Song(title: 'Taxes', artist: 'Geese', links: {'spotify': 'https://open.spotify.com/track/1', 'songlink': 'https://lis.tn/x'}));
      expect(d.first.url.toString(), 'https://open.spotify.com/track/1');
      expect(d.last.id, 'songlink');
    });
  });

  group('AudD', () {
    test('a match becomes a song with direct links', () async {
      late http.BaseRequest seen;
      final client = MockClient((req) async {
        seen = req;
        return http.Response(
          jsonEncode({
            'status': 'success',
            'result': {
              'artist': 'Geese',
              'title': 'Taxes',
              'album': '3D Country',
              'song_link': 'https://lis.tn/abc',
              'spotify': {
                'external_urls': {'spotify': 'https://open.spotify.com/track/xyz'},
              },
              'apple_music': {'url': 'https://music.apple.com/x'},
            },
          }),
          200,
        );
      });
      final s = await AuddRecognizer('tok', client: client).identify(Uint8List(100));
      expect(seen.url.host, 'api.audd.io');
      expect(s!.display, 'Geese — Taxes');
      expect(s.source, SongSource.identified);
      expect(s.links, {'spotify': 'https://open.spotify.com/track/xyz', 'apple': 'https://music.apple.com/x', 'songlink': 'https://lis.tn/abc'});
    });

    test('no match is null; service errors are explained', () async {
      final none = MockClient((_) async => http.Response('{"status":"success","result":null}', 200));
      expect(await AuddRecognizer('t', client: none).identify(Uint8List(1)), isNull);
      final bad = MockClient((_) async => http.Response('{"status":"error","error":{"error_code":900,"error_message":"Wrong API token"}}', 200));
      await expectLater(AuddRecognizer('t', client: bad).identify(Uint8List(1)), throwsA(isA<RecognizeException>().having((e) => e.message, 'm', contains('Wrong API token'))));
    });
  });

  group('sampler', () {
    test('reads a capped slice of a plain stream', () async {
      final client = MockClient.streaming((req, _) async => http.StreamedResponse(Stream.fromIterable([Uint8List(100000), Uint8List(100000), Uint8List(100000)]), 200));
      final bytes = await StreamSampler(client: client).sample(radio, seconds: 10);
      expect(bytes.length, greaterThanOrEqualTo(160000));
      expect(bytes.length, lessThan(300000));
    });

    test('follows an HLS playlist to its newest segments', () async {
      final client = MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('master.m3u8')) return http.Response('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=128000\nlow/index.m3u8\n', 200);
        if (p.endsWith('index.m3u8')) return http.Response('#EXTM3U\n#EXTINF:6,\nseg1.aac\n#EXTINF:6,\nseg2.aac\n', 200);
        return http.Response.bytes(Uint8List(60000), 200);
      });
      final s = Station(id: 'h', name: 'H', url: 'https://x.test/live/master.m3u8', country: '', countryCode: '', codec: 'AAC', bitrate: 64, clicks: 1);
      expect((await StreamSampler(client: client).sample(s)).length, 120000);
    });
  });

  group('AppState', () {
    test('stream titles become the song, go to the log, and clear on a new station', () async {
      final player = FakePlayer();
      final s = AppState(api: FakeApi(), player: player, store: await memoryStore());
      await s.init();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      player.title.add('Geese - Taxes');
      await flush();
      expect(s.song!.display, 'Geese — Taxes');
      expect(s.nowPlayingText, 'Geese — Taxes');
      expect(s.songLog.single.title, 'Taxes');
      player.title.add('Station a'); // the station's own name isn't a song
      await flush();
      expect(s.song, isNull);
      player.title.add('Geese - Taxes');
      await flush();
      expect(s.songLog.length, 1, reason: 'same song again is not logged twice');
      await s.playFrom(s.stations, s.stations[1]);
      expect(s.song, isNull);
      s.dispose();
    });

    test('"What’s this song?" samples the stream and shows the match', () async {
      final player = FakePlayer();
      final sampler = FakeSampler();
      final rec = FakeRecognizer(const Song(title: 'Taxes', artist: 'Geese', source: SongSource.identified));
      final s = AppState(api: FakeApi(), player: player, store: await memoryStore(), sampler: sampler, recognizer: rec);
      await s.init();
      expect(s.canIdentify, isFalse, reason: 'nothing tuned');
      await s.playFrom(s.stations, s.stations.first);
      expect(s.canIdentify, isTrue);
      await s.identifySong();
      expect(sampler.calls, 1);
      expect(s.song!.source, SongSource.identified);
      expect(s.message, contains('Geese — Taxes'));

      rec.result = null;
      await s.identifySong();
      expect(s.message, contains('Couldn’t identify'));
      rec.error = const RecognizeException('Wrong API token');
      await s.identifySong();
      expect(s.message, 'Wrong API token');
      expect(s.identifying, isFalse);
      s.dispose();
    });

    test('"Shazam it" opens Shazam, or its store page when it isn’t installed', () async {
      final device = FakeDevice();
      final s = AppState(api: FakeApi(), player: FakePlayer(), store: await memoryStore(), device: device);
      await s.init();
      expect(s.canShazam, isFalse, reason: 'nothing tuned');
      await s.playFrom(s.stations, s.stations.first);
      expect(s.canShazam, isTrue);
      await s.openShazam();
      expect(device.shazamCalls, 1);
      expect(s.message, contains('keeps playing'));
      device.shazam = 'store';
      await s.openShazam();
      expect(s.message, contains('Install Shazam'));
      s.dispose();
    });

    test('a token set in Settings turns recognition on and stays on this phone', () async {
      final s = AppState(api: FakeApi(), player: FakePlayer(), store: await memoryStore(), sampler: FakeSampler());
      await s.init();
      expect(s.recognizer, isNull);
      s.setRecognitionToken('  abc ');
      await flush();
      expect(s.recognizer, isA<AuddRecognizer>());
      expect(s.buildBackup()['prefs'], isNot(contains('skyband_audd_token')));
      s.dispose();
    });
  });
}
