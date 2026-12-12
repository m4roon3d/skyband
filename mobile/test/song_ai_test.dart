import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/agent.dart';
import 'package:skyband/services/album_art.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/song.dart';
import 'package:skyband/services/song_ai.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

/// Answers text questions with [reply] and audio with [heard].
class ScriptedAi extends AiModel {
  ScriptedAi({this.reply = '', this.heard = '', this.audio = true});
  String reply;
  String heard;
  final bool audio;
  final asked = <String>[];
  final listenedTo = <String>[];

  @override
  String get name => 'Scripted';
  @override
  bool get hearsAudio => audio;

  @override
  Future<String> ask(String system, String prompt, {int maxTokens = 500}) async {
    asked.add(prompt);
    return reply;
  }

  @override
  Future<String> listen(Uint8List audio, String mime, String prompt) async {
    listenedTo.add(prompt);
    return heard;
  }
}

class OneSampler extends StreamSampler {
  int calls = 0;
  int lastSeconds = 0;
  @override
  Future<Uint8List> sample(Station s, {int seconds = 10}) async {
    calls++;
    lastSeconds = seconds;
    return Uint8List(20000);
  }
}

class NoRecognizer implements SongRecognizer {
  @override
  String get name => 'AudioTag';
  @override
  int get sampleSeconds => 15;
  @override
  Future<Song?> identify(Uint8List audio) async => null;
}

/// iTunes knows only [apple] ("artist|title"); Deezer knows only [deezer].
http.Client catalogues({Set<String> apple = const {}, Set<String> deezer = const {}, List<String>? log}) => MockClient((req) async {
      log?.add('${req.url.host} ${req.url.queryParameters['term'] ?? req.url.queryParameters['q'] ?? req.url.queryParameters['url']}');
      if (req.url.host == 'itunes.apple.com') {
        final term = req.url.queryParameters['term']!;
        final hits = [
          for (final k in apple)
            if (term == k.replaceAll('|', ' '))
              {
                'artistName': k.split('|')[0],
                'trackName': k.split('|')[1],
                'artworkUrl100': 'https://is1-ssl.mzstatic.com/image/thumb/a/source/100x100bb.jpg',
                'trackViewUrl': 'https://music.apple.com/in/album/x/1?i=1',
              },
        ];
        return http.Response(jsonEncode({'resultCount': hits.length, 'results': hits}), 200);
      }
      if (req.url.host == 'api.deezer.com') {
        final q = req.url.queryParameters['q']!;
        final hits = [
          for (final k in deezer)
            if (q == k.replaceAll('|', ' '))
              {
                'title': k.split('|')[1],
                'link': 'https://www.deezer.com/track/77',
                'artist': {'name': k.split('|')[0]},
                'album': {'cover_xl': 'https://e-cdns-images.dzcdn.net/images/cover/x/1000x1000.jpg'},
              },
        ];
        return http.Response(jsonEncode({'data': hits}), 200);
      }
      if (req.url.host == 'api.song.link') {
        return http.Response(jsonEncode({
          'pageUrl': 'https://song.link/d/77',
          'linksByPlatform': {
            'spotify': {'url': 'https://open.spotify.com/track/sp77'},
          },
        }), 200);
      }
      return http.Response('nope', 404);
    });

Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await flush();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('reading the AI', () {
    test('title fix: names, other spelling and search text', () {
      final g = parseSongGuess('Sure! ```json\n{"song": true, "artist": "Shadmehr Aghili", "title": "Bi Gharar", '
          '"artist_alt": "شادمهر عقیلی", "title_alt": "بی قرار", "language": "Persian", "query": "Shadmehr Aghili Bi Gharar"}\n```')!;
      expect(g.isSong, isTrue);
      expect(g.candidates.map((s) => s.display), ['Shadmehr Aghili — Bi Gharar', 'شادمهر عقیلی — بی قرار', 'Shadmehr Aghili — بی قرار', 'شادمهر عقیلی — Bi Gharar']);
      expect(g.toSong().source, SongSource.guess);
      expect(searchText(g.toSong()), 'Shadmehr Aghili Bi Gharar');
    });

    test('jingles, talk and lyric-only answers', () {
      expect(parseSongGuess('{"song": false}')!.isSong, isFalse);
      expect(parseSongGuess('{"music": false}')!.isSong, isFalse);
      expect(parseSongGuess('no idea'), isNull);
      final g = parseSongGuess('{"music": true, "artist": "", "title": "", "lyric": "to ke miri az pishe man"}')!;
      expect(g.named, isFalse);
      expect(g.candidates, isEmpty);
      final s = g.toSong();
      expect(s.title, 'Unknown song');
      expect(s.note, 'to ke miri az pishe man');
      expect(searchText(s), 'to ke miri az pishe man', reason: 'search by the lyric');
    });

    test('prompts carry the station and what it says is playing', () {
      final station = st('pv', name: 'Persian Vibe Radio');
      expect(titlePrompt(Song.parse('Ebi - Khalij'), station), allOf(contains('Persian Vibe Radio'), contains('"Ebi - Khalij"')));
      final p = identifyPrompt(station, onAir: Song.parse('Ebi - Khalij'), recent: [Song.parse('Googoosh - Pol')]);
      expect(p, allOf(contains('Persian Vibe Radio'), contains('Ebi — Khalij'), contains('Googoosh — Pol'), contains('lyric')));
    });

    test('songs keep the new fields in the saved list', () {
      const s = Song(title: 'Pol', artist: 'Googoosh', source: SongSource.guess, query: 'googoosh pol', note: 'line', onCatalogue: false);
      final back = Song.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map)!;
      expect(back.source, SongSource.guess);
      expect(back.query, 'googoosh pol');
      expect(back.note, 'line');
      expect(back.onCatalogue, isFalse);
      expect(Song.fromJson({'t': 'Old', 'a': 'X'})!.onCatalogue, isNull, reason: 'lists saved before this still load');
    });

    test('Spotify opens its app search unless there is an exact link', () {
      final l = songLinks(Song.parse('Ebi - Khalij')).first;
      expect(l.id, 'spotify');
      expect(l.app.toString(), 'spotify:search:Ebi%20Khalij');
      final exact = songLinks(const Song(title: 'Khalij', artist: 'Ebi', links: {'spotify': 'https://open.spotify.com/track/1'})).first;
      expect(exact.app, isNull);
    });
  });

  group('finding the song for exact links', () {
    test('the AI’s spelling finds a song the station misspelt, on Deezer', () async {
      final log = <String>[];
      final client = catalogues(deezer: {'Shadmehr Aghili|Bi Gharar'}, log: log);
      final ai = ScriptedAi(reply: '{"song": true, "artist": "Shadmehr Aghili", "title": "Bi Gharar", "query": "Shadmehr Aghili Bi Gharar"}');
      final player = FakePlayer();
      final s = AppState(
        api: FakeApi(),
        player: player,
        store: await memoryStore(),
        ai: ai,
        artClient: AlbumArtClient(client: client),
        deezerClient: DeezerClient(client: client),
        linkClient: SongLinkClient(client: client),
      );
      await s.init();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      player.title.add('PersianVibe | Shadmehr - Bigharar');
      await settle();
      expect(ai.asked, hasLength(1));
      expect(s.song!.onCatalogue, isTrue);
      expect(s.song!.links['spotify'], 'https://open.spotify.com/track/sp77');
      expect(s.song!.links['deezer'], 'https://www.deezer.com/track/77');
      expect(s.albumArt.toString(), contains('dzcdn'));
      expect(s.songLog.first.links['spotify'], 'https://open.spotify.com/track/sp77');
      expect(log.where((l) => l.startsWith('api.song.link')).single, contains('deezer.com/track/77'));
      s.dispose();
    });

    test('a song no catalogue has is marked, with the AI’s search text, and asked about once', () async {
      final client = catalogues();
      final ai = ScriptedAi(reply: '{"song": true, "artist": "Graham Pask", "title": "He Walks The Goats", "query": "Graham Pask He Walks The Goats"}');
      final player = FakePlayer();
      final s = AppState(
        api: FakeApi(),
        player: player,
        store: await memoryStore(),
        ai: ai,
        artClient: AlbumArtClient(client: client),
        deezerClient: DeezerClient(client: client),
        linkClient: SongLinkClient(client: client),
      );
      await s.init();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      player.title.add('Graham Pask - He Walks The Goats Through Town Every Evening At Seven');
      await settle();
      expect(s.song!.onCatalogue, isFalse);
      expect(searchText(s.song!), 'Graham Pask He Walks The Goats');
      expect(s.albumArt, isNull);
      expect(s.songLog.first.onCatalogue, isFalse);

      player.title.add('Station ID');
      await settle();
      player.title.add('Graham Pask - He Walks The Goats Through Town Every Evening At Seven');
      await settle();
      expect(ai.asked, hasLength(1), reason: 'the repeat came from the cache');
      s.dispose();
    });

    test('without an AI key or Deezer nothing is marked missing (only Apple was asked)', () async {
      final client = catalogues();
      final player = FakePlayer();
      final s = AppState(api: FakeApi(), player: player, store: await memoryStore(), artClient: AlbumArtClient(client: client));
      await s.init();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      player.title.add('Nobody - Unknown Song');
      await settle();
      expect(s.song!.onCatalogue, isNull);
      s.dispose();
    });
  });

  group('“What’s this song?” with the AI listening', () {
    Future<(AppState, FakePlayer)> make(ScriptedAi ai, http.Client client, {SongRecognizer? rec, OneSampler? sampler}) async {
      final player = FakePlayer();
      final s = AppState(
        api: FakeApi(),
        player: player,
        store: await memoryStore(),
        ai: ai,
        sampler: sampler ?? OneSampler(),
        recognizer: rec,
        artClient: AlbumArtClient(client: client),
        deezerClient: DeezerClient(client: client),
        linkClient: SongLinkClient(client: client),
      );
      await s.init();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      return (s, player);
    }

    test('a Gemini key alone turns it on; a confirmed guess becomes “Identified”', () async {
      final ai = ScriptedAi(heard: '{"music": true, "artist": "Googoosh", "title": "Pol", "lyric": "pol, pol", "confidence": "high"}');
      final (s, _) = await make(ai, catalogues(apple: {'Googoosh|Pol'}));
      expect(s.canIdentify, isTrue);
      await s.identifySong();
      expect(ai.listenedTo.single, contains(s.current!.name));
      expect(s.message, contains('Best guess: Googoosh — Pol'));
      await settle();
      expect(s.song!.source, SongSource.identified);
      expect(s.song!.onCatalogue, isTrue);
      expect(s.song!.note, 'pol, pol');
      expect(s.song!.links['spotify'], 'https://open.spotify.com/track/sp77');
      expect(ai.asked, isEmpty, reason: 'no extra title clean-up for an AI guess');
      s.dispose();
    });

    test('an unconfirmed guess stays a best guess, marked as not on streaming services', () async {
      final ai = ScriptedAi(heard: '{"music": true, "artist": "Theo Lambert", "title": "Sans Manteau", "title_alt": "Sans manteau", "lyric": "sans manteau"}');
      final (s, _) = await make(ai, catalogues());
      await s.identifySong();
      await settle();
      expect(s.song!.source, SongSource.guess);
      expect(s.song!.onCatalogue, isFalse);
      expect(s.identifying, isFalse);
      s.dispose();
    });

    test('talk, no answer and a lyric-only answer', () async {
      final ai = ScriptedAi(heard: '{"music": false}');
      final (s, _) = await make(ai, catalogues());
      await s.identifySong();
      expect(s.message, contains('talk or an ad'));
      expect(s.song, isNull);
      ai.heard = 'I am not sure';
      await s.identifySong();
      expect(s.message, contains('didn’t give an answer'));
      ai.heard = '{"music": true, "artist": "", "title": "", "lyric": "to ke miri"}';
      await s.identifySong();
      expect(s.song!.title, 'Unknown song');
      expect(searchText(s.song!), 'to ke miri');
      s.dispose();
    });

    test('the recognition service goes first; the AI listens to the same sample when it misses', () async {
      final ai = ScriptedAi(heard: '{"music": true, "artist": "Ebi", "title": "Khalij"}');
      final sampler = OneSampler();
      final (s, _) = await make(ai, catalogues(apple: {'Ebi|Khalij'}), rec: NoRecognizer(), sampler: sampler);
      await s.identifySong();
      expect(sampler.calls, 1);
      expect(sampler.lastSeconds, 15);
      expect(ai.listenedTo, hasLength(1));
      await settle();
      expect(s.song!.display, 'Ebi — Khalij');
      expect(s.song!.source, SongSource.identified);
      s.dispose();
    });

    test('without a listening model it isn’t offered (Claude can’t hear audio)', () async {
      final (s, _) = await make(ScriptedAi(audio: false), catalogues());
      expect(s.canIdentify, isFalse);
      s.dispose();
    });
  });
}
