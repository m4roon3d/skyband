import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skyband/services/album_art.dart';
import 'package:skyband/services/media_session.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/song.dart';
import 'package:skyband/services/surfaces.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

http.Response itunes(List<Map<String, String>> results) => http.Response(
      jsonEncode({'resultCount': results.length, 'results': results}),
      200,
      headers: {'content-type': 'application/json'},
    );

Map<String, String> hit(String artist, String track, [String id = '1']) =>
    {'artistName': artist, 'trackName': track, 'artworkUrl100': 'https://is1-ssl.mzstatic.com/image/thumb/$id/source/100x100bb.jpg'};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('matching', () {
    final s = Song.parse('Daft Punk - Get Lucky');
    test('accepts the same song with extras in the title or featured artists', () {
      expect(AlbumArtClient.matches(s, 'Daft Punk', 'Get Lucky'), isTrue);
      expect(AlbumArtClient.matches(s, 'Daft Punk, Pharrell Williams & Nile Rodgers', 'Get Lucky (feat. Pharrell Williams)'), isTrue);
      expect(AlbumArtClient.matches(s, 'Daft Punk', 'Get Lucky - Radio Edit'), isTrue);
    });
    test('rejects covers, other songs and title-only matches', () {
      expect(AlbumArtClient.matches(s, 'Karaoke All Stars', 'Get Lucky'), isFalse);
      expect(AlbumArtClient.matches(s, 'Daft Punk', 'One More Time'), isFalse);
      expect(AlbumArtClient.matches(Song.parse('Get Lucky'), 'Daft Punk', 'Get Lucky'), isFalse);
    });
  });

  test('find picks the first matching result at 600 px, and caches', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      expect(req.url.host, 'itunes.apple.com');
      return itunes([hit('Karaoke Hits', 'Get Lucky', 'k'), hit('Daft Punk', 'Get Lucky', 'dp')]);
    });
    final c = AlbumArtClient(client: client);
    final u = await c.find(Song.parse('Daft Punk - Get Lucky'));
    expect(u.toString(), 'https://is1-ssl.mzstatic.com/image/thumb/dp/source/600x600bb.jpg');
    await c.find(Song.parse('Daft Punk - Get Lucky'));
    expect(calls, 1);
    expect(await c.find(Song.parse('Just A Title')), isNull);
    expect(calls, 1, reason: 'no lookup without an artist');
  });

  test('the cover follows the song, clears with the station, and reaches the lock screen', () async {
    final client = MockClient((req) async => req.url.queryParameters['term']!.contains('Geese') ? itunes([hit('Geese', 'Taxes', 'g')]) : itunes([]));
    final player = FakePlayer();
    final session = FakeSession();
    final s = AppState(api: FakeApi(), player: player, store: await memoryStore(), artClient: AlbumArtClient(client: client));
    await s.init();
    final sync = SurfaceSync(app: s, session: session)..start();
    await s.playFrom(s.stations, s.stations.first);
    player.status.add(PlayerStatus.playing);
    player.title.add('Geese - Taxes');
    await flush();
    await flush();
    expect(s.albumArt.toString(), contains('/g/source/600x600bb.jpg'));
    expect(session.published.whereType<SessionInfo>().last.artUri, s.albumArt);

    player.title.add('Nobody - Unknown Song');
    await flush();
    await flush();
    expect(s.albumArt, isNull, reason: 'no match, no cover');

    player.title.add('Geese - Taxes');
    await flush();
    await flush();
    expect(s.albumArt, isNotNull);
    await s.playFrom(s.stations, s.stations[1]);
    expect(s.albumArt, isNull);
    sync.stop();
    s.dispose();
  });
}
