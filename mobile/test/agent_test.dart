import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/agent.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/song.dart';
import 'package:skyband/services/store.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

Station tagged(String id, String name, {String tags = '', String language = '', String cc = 'IN', int clicks = 100, String codec = 'MP3'}) => Station(
      id: id,
      name: name,
      url: 'https://stream.example.com/$id',
      country: cc == 'IN' ? 'India' : cc,
      countryCode: cc,
      tags: tags,
      language: language,
      codec: codec,
      bitrate: 128,
      clicks: clicks,
    );

class FakeAi extends AiModel {
  FakeAi({this.reply = '', this.audio = true});
  String reply;
  final bool audio;
  final asked = <String>[];
  int listened = 0;
  Object? error;

  @override
  String get name => 'Fake';
  @override
  bool get hearsAudio => audio;

  @override
  Future<String> ask(String system, String prompt, {int maxTokens = 500}) async {
    asked.add(prompt);
    if (error != null) throw error!;
    return reply;
  }

  @override
  Future<String> listen(Uint8List audio, String mime, String prompt) async {
    listened++;
    await Future<void>.delayed(const Duration(milliseconds: 5)); // a real call takes time; lets timers run
    if (error != null) throw error!;
    return reply;
  }
}

class CountingSampler extends StreamSampler {
  int calls = 0;
  @override
  Future<Uint8List> sample(Station s, {int seconds = 10}) async {
    calls++;
    return Uint8List(20000);
  }
}

void main() {
  group('mood plans', () {
    test('word match: “upbeat Tamil retro” → dance/pop/retro tags, Tamil, India', () {
      final p = MoodPlan.guess('upbeat Tamil retro');
      expect(p.tags, containsAll(['dance', 'pop', 'retro', 'oldies']));
      expect(p.languages, ['tamil']);
      expect(p.countries, ['IN']);
      expect(p.label, 'Upbeat Tamil Retro');
    });

    test('word match: decades and moods; nonsense gives an empty plan', () {
      final p = MoodPlan.guess('calm instrumental for a rainy drive, 80s please');
      expect(p.tags, containsAll(['chillout', 'instrumental', '80s']));
      expect(p.tags.length, lessThanOrEqualTo(5));
      expect(MoodPlan.guess('xyzzy plugh').isEmpty, isTrue);
    });

    test('model JSON: fenced, normalised, bad country codes dropped', () {
      final j = extractJson('Sure!\n```json\n{"tags":["Persian","Pop"],"languages":["persian"],"countries":["ir","Iran"],"label":"Persian pop"}\n```');
      final p = MoodPlan.fromJson(j!);
      expect(p.tags, ['persian', 'pop']);
      expect(p.countries, ['IR']);
      expect(p.label, 'Persian pop');
      expect(extractJson('no json here'), isNull);
    });

    test('queries: tag × language, then the language on its own; at most 12', () {
      const p = MoodPlan(tags: ['retro', 'oldies'], languages: ['tamil']);
      expect(p.queries(), [
        {'tag': 'retro', 'language': 'tamil', 'limit': '60'},
        {'tag': 'oldies', 'language': 'tamil', 'limit': '60'},
        {'language': 'tamil', 'limit': '100'},
      ]);
      const wide = MoodPlan(tags: ['a', 'b', 'c', 'd', 'e'], countries: ['IN', 'US', 'GB']);
      expect(wide.queries().length, 12);
    });

    test('ranking: tag and language matches first, skipped/failed/unrelated left out, one per name', () {
      const p = MoodPlan(tags: ['retro'], languages: ['tamil']);
      final ranked = rankForMood(p, [
        tagged('pop', 'Hits FM', tags: 'pop'),
        tagged('lang', 'Tamil FM', language: 'tamil'),
        tagged('both', 'Tamil Retro', tags: 'retro,oldies', language: 'tamil'),
        tagged('both2', 'Tamil Retro', tags: 'retro', language: 'tamil'),
        tagged('skip', 'Old Songs', tags: 'retro', language: 'tamil'),
        tagged('dead', 'Gaana Retro', tags: 'retro', language: 'tamil'),
      ], skipped: {'skip'}, failed: {'dead'});
      expect(ranked.map((s) => s.id), ['both', 'lang']);
    });
  });

  group('models', () {
    test('Claude: key header, Haiku model, text out', () async {
      late http.Request seen;
      final client = MockClient((req) async {
        seen = req;
        return http.Response(jsonEncode({
          'content': [
            {'type': 'text', 'text': '{"tags":["jazz"]}'},
          ],
        }), 200);
      });
      final out = await ClaudeModel('k1', client: client).ask('sys', 'jazz please');
      expect(out, '{"tags":["jazz"]}');
      expect(seen.url.toString(), 'https://api.anthropic.com/v1/messages');
      expect(seen.headers['x-api-key'], 'k1');
      expect(seen.headers['anthropic-version'], '2023-06-01');
      final body = jsonDecode(seen.body) as Map;
      expect(body['model'], ClaudeModel.defaultModel);
      expect(body['system'], 'sys');
    });

    test('a rejected key is a clear message', () async {
      final client = MockClient((_) async => http.Response('{}', 401));
      await expectLater(ClaudeModel('bad', client: client).ask('s', 'p'), throwsA(isA<AgentException>().having((e) => e.message, 'message', contains('rejected'))));
      await expectLater(ClaudeModel('k', client: client).listen(Uint8List(1), 'audio/mp3', 'p'), throwsA(isA<AgentException>()));
    });

    test('Gemini: audio goes inline as base64, thoughts are skipped', () async {
      late Map body;
      late http.Request seen;
      final client = MockClient((req) async {
        seen = req;
        body = jsonDecode(req.body) as Map;
        return http.Response(jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'thinking', 'thought': true},
                  {'text': '{"speech":true,"language":"Persian","english":"Good morning"}'},
                ],
              },
            },
          ],
        }), 200);
      });
      final g = GeminiModel('g1', client: client);
      expect(g.hearsAudio, isTrue);
      final out = await g.listen(Uint8List.fromList([1, 2, 3]), 'audio/aac', captionPrompt);
      expect(seen.headers['x-goog-api-key'], 'g1');
      expect(seen.url.path, contains('${GeminiModel.defaultModel}:generateContent'));
      final parts = ((body['contents'] as List).first as Map)['parts'] as List;
      expect((parts.first as Map)['inlineData'], {'mimeType': 'audio/aac', 'data': base64Encode([1, 2, 3])});
      expect(parseCaption(out)!.english, 'Good morning');
    });
  });

  group('digest', () {
    final now = DateTime(2026, 12, 11, 9);
    HeardSong h(String t, String a, int daysAgo, {String tags = 'persian,pop', String station = 'Radio Javan'}) =>
        HeardSong(title: t, artist: a, at: now.subtract(Duration(days: daysAgo)), station: station, country: 'Iran', tags: tags);

    test('last 7 days only, unique tracks, plain-counted summary and playlist text', () {
      final d = WeeklyDigest.of([
        h('Song A', 'Googoosh', 1),
        h('Song A', 'Googoosh', 2),
        h('Song B', 'Ebi', 3, tags: 'persian,80s,music'),
        h('Old', 'X', 9),
      ], now);
      expect(d.songs.length, 3);
      expect(d.tracks.length, 2);
      expect(d.summary, 'You heard 2 songs, mostly persian and pop.');
      expect(d.topArtists.first, ('Googoosh', 2));
      expect(d.topTags.map((t) => t.$1), isNot(contains('music')));
      expect(d.playlistText, 'Googoosh — Song A\nEbi — Song B');
      expect(d.prompt, contains('You heard 2 songs'));
    });

    test('week keys change on Monday', () {
      expect(weekKey(DateTime(2026, 12, 13)), weekKey(DateTime(2026, 12, 7)));
      expect(weekKey(DateTime(2026, 12, 14)), isNot(weekKey(DateTime(2026, 12, 13))));
    });

    test('heard songs round-trip through JSON', () {
      final s = h('T', 'A', 0);
      final back = HeardSong.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back!.display, 'A — T');
      expect(back.at, s.at);
      expect(HeardSong.fromJson({'t': 1}), isNull);
    });
  });

  group('dead stations', () {
    final dead = tagged('d', 'Radio Kiss Kiss', cc: 'IT');

    test('same name in the same country is a plain-code match; lookalikes need a model', () {
      final r = findReplacements(dead, [
        dead,
        tagged('same-url', 'Radio Kiss Kiss', cc: 'IT').copyUrl(dead.url),
        tagged('other-country', 'Radio Kiss Kiss', cc: 'BR'),
        tagged('ok', 'RADIO KISS-KISS', cc: 'IT'),
        tagged('look', 'Kiss Kiss Italia', cc: 'IT'),
        tagged('no', 'Radio Deejay', cc: 'IT'),
      ]);
      expect(r.same.map((s) => s.id), ['ok']);
      expect(r.maybe.map((s) => s.id), ['look']);
      expect(findReplacements(dead, [tagged('ok', 'Radio Kiss Kiss', cc: 'IT')], exclude: {'ok'}).same, isEmpty);
    });

    test('the model’s pick is read from JSON; -1 or junk is no match', () {
      final c = [tagged('a', 'A'), tagged('b', 'B')];
      expect(pickMatch('{"match": 1}', c)!.id, 'b');
      expect(pickMatch('{"match": -1}', c), isNull);
      expect(pickMatch('{"match": 7}', c), isNull);
      expect(pickMatch('maybe', c), isNull);
      expect(sameStationPrompt(dead, c), contains('0. name: A'));
    });
  });

  group('captions', () {
    test('audio types: AAC, MP3, OGG; HLS can’t be sent', () {
      expect(audioMime(tagged('a', 'A', codec: 'AAC+')), 'audio/aac');
      expect(audioMime(tagged('m', 'M')), 'audio/mp3');
      expect(audioMime(tagged('o', 'O', codec: 'OGG')), 'audio/ogg');
      expect(audioMime(tagged('h', 'H', codec: 'HLS')), isNull);
    });

    test('music is not a caption; plain text still is', () {
      expect(parseCaption('{"speech":false,"english":""}')!.music, isTrue);
      expect(parseCaption('{"speech":true,"language":"Arabic","english":"Hello"}')!.language, 'Arabic');
      expect(parseCaption('Hello there')!.english, 'Hello there');
      expect(parseCaption('  '), isNull);
    });
  });

  group('app', () {
    late FakeApi api;
    late FakePlayer player;
    final clock = DateTime(2026, 12, 11, 9);

    Future<AppState> make({AiModel? ai, StreamSampler? sampler, Map<String, Object> seed = const {}}) async {
      api = FakeApi();
      player = FakePlayer();
      final s = AppState(api: api, player: player, store: await memoryStore(seed), ai: ai, sampler: sampler, clock: () => clock);
      await s.init();
      return s;
    }

    test('ask for a mood: the model’s plan, searched, ranked and queued', () async {
      final ai = FakeAi(reply: '{"tags":["retro"],"languages":["tamil"],"countries":["IN"],"label":"Tamil retro"}');
      final s = await make(ai: ai);
      api.directory = [tagged('t1', 'Tamil Retro FM', tags: 'retro', language: 'tamil'), tagged('x', 'News', tags: 'news')];
      expect(await s.askMood('upbeat tamil retro for the drive'), isTrue);
      expect(ai.asked.single, 'upbeat tamil retro for the drive');
      expect(api.searches, anyElement(equals({'tag': 'retro', 'language': 'tamil', 'limit': '60'})));
      expect(s.queue.map((x) => x.id), ['t1']);
      expect(s.current!.id, 't1');
      expect(s.moodQueue, 'Tamil retro');
      expect(s.message, contains('1 station queued'));
      expect(s.moodBusy, isFalse);
      s.dispose();
    });

    test('without a key (or when the model fails) the word match still works', () async {
      final ai = FakeAi()..error = const AgentException('Claude rejected the API key');
      final s = await make(ai: ai);
      api.directory = [tagged('j', 'Jazz Lounge', tags: 'jazz')];
      expect(await s.askMood('jazz'), isTrue);
      expect(s.current!.id, 'j');
      final plain = await make();
      expect(plain.agentOn, isFalse);
      api.directory = [];
      expect(await plain.askMood('xyzzy'), isFalse);
      expect(plain.message, contains('Couldn’t turn'));
      s.dispose();
      plain.dispose();
    });

    test('Android Auto: a spoken mood that matches no station name becomes a mood queue', () async {
      final s = await make();
      api.directory = [tagged('c', 'Chill Out Zone', tags: 'chillout,ambient')];
      await s.carPlaySearch('calm music for a rainy drive');
      expect(s.current!.id, 'c');
      s.dispose();
    });

    test('a station skipped within a minute is remembered and left out of mood queues', () async {
      final s = await make();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      await flush();
      await s.next();
      expect(s.skipped, contains('a'));
      final again = AppState(api: api, player: FakePlayer(), store: s.store);
      await again.init();
      expect(again.skipped, contains('a'), reason: 'kept across restarts');
      s.dispose();
      again.dispose();
    });

    test('songs heard are logged with their station, once each, for the weekly digest', () async {
      final s = await make();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      await flush();
      player.title.add('Geese - Taxes');
      await flush();
      player.title.add('Station a');
      await flush();
      player.title.add('Geese - Taxes');
      await flush();
      expect(s.heard.length, 1);
      expect(s.heard.first.station, 'Station a');
      expect(s.digest.summary, 'You heard 1 song.');
      expect(s.store.getJson('skyband_heard'), isA<List<Object?>>());
      expect(s.digestReady, isFalse, reason: 'needs at least 3 songs');
      s.dispose();
    });

    test('the digest note comes from the model, once per week; keys never go in a backup', () async {
      final ai = FakeAi(reply: 'You heard 3 songs, mostly Persian pop.');
      final s = await make(ai: ai);
      await s.playFrom(s.stations, s.stations.first);
      for (final t in ['A - 1', 'B - 2', 'C - 3']) {
        player.title.add(t);
        await flush();
      }
      expect(s.digestReady, isTrue);
      await s.describeWeek();
      expect(s.digestNote, 'You heard 3 songs, mostly Persian pop.');
      s.markDigestSeen();
      expect(s.digestReady, isFalse);
      s.setAgentKeys(claude: ' sk-ant ', gemini: 'g');
      await flush();
      expect(s.claudeKey, 'sk-ant');
      expect(Store.deviceOnly, containsAll([AppState.claudeKeyPref, AppState.geminiKeyPref]));
      expect(s.buildBackup()['prefs'] as Map, isNot(contains(AppState.claudeKeyPref)));
      s.dispose();
    });

    test('a dead saved station is swapped for a working copy and played', () async {
      final s = await make();
      final dead = tagged('kk', 'Radio Kiss Kiss', cc: 'IT');
      s.toggleFavorite(dead);
      api.local = [tagged('kk2', 'Radio Kiss Kiss', cc: 'IT')];
      await s.playFrom(s.favorites, dead);
      player.status.add(PlayerStatus.error);
      for (var i = 0; i < 5; i++) {
        await flush();
      }
      expect(s.favorites.single.id, 'kk2');
      expect(s.current!.id, 'kk2');
      expect(player.log, contains('load kk2'));
      expect(s.message, contains('Fixed'));
      // If the copy fails too, skyband gives up rather than looping.
      player.status.add(PlayerStatus.error);
      await flush();
      expect(s.failed, contains('kk2'));
      expect(s.message, contains('didn’t start'));
      expect(s.favorites.single.id, 'kk2');
      s.dispose();
    });

    test('a lookalike is only swapped in when the model says it is the same station', () async {
      final ai = FakeAi(reply: '{"match": -1}');
      final s = await make(ai: ai);
      final dead = tagged('kk', 'Radio Kiss Kiss', cc: 'IT');
      s.toggleFavorite(dead);
      api.local = [tagged('look', 'Radio Kiss Kiss Italia', cc: 'IT')];
      await s.playFrom([dead], dead);
      player.status.add(PlayerStatus.error);
      for (var i = 0; i < 5; i++) {
        await flush();
      }
      expect(ai.asked, hasLength(1));
      expect(s.favorites.single.id, 'kk', reason: 'model said no match');
      expect(s.message, contains('didn’t start'));

      ai.reply = '{"match": 0}';
      final t = await make(ai: ai);
      t.toggleFavorite(dead);
      api.local = [tagged('look', 'Radio Kiss Kiss Italia', cc: 'IT')];
      await t.playFrom([dead], dead);
      player.status.add(PlayerStatus.error);
      for (var i = 0; i < 5; i++) {
        await flush();
      }
      expect(t.favorites.single.id, 'look');
      s.dispose();
      t.dispose();
    });

    test('captions: samples the stream while playing and shows English, skips music, stops on repeated errors', () async {
      final ai = FakeAi(reply: '{"speech":true,"language":"Persian","english":"The news at nine"}');
      final sampler = CountingSampler();
      final s = await make(ai: ai, sampler: sampler);
      expect(s.canTranslate, isTrue);
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      await flush();
      s.setTranslate(true);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(s.captions.first.english, 'The news at nine');
      expect(s.captions.first.language, 'Persian');
      expect(s.captions.length, lessThanOrEqualTo(4));
      ai.reply = '{"speech":false}';
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(s.captionMusic, isTrue);
      ai.error = const AgentException('Gemini rejected the API key');
      await Future<void>.delayed(const Duration(seconds: 4));
      expect(s.translating, isFalse);
      expect(s.message, contains('Captions stopped'));
      expect(sampler.calls, greaterThan(1));
      s.dispose();
    });

    test('captions pause while skyband is in the background, and pick up again on return', () async {
      final ai = FakeAi(reply: '{"speech":true,"language":"Persian","english":"Hello"}');
      final sampler = CountingSampler();
      final s = await make(ai: ai, sampler: sampler);
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      await flush();
      s.setForeground(false);
      s.setTranslate(true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(sampler.calls, 0, reason: 'no stream copy or Gemini call while nobody can read it');
      expect(s.translating, isTrue);
      s.setForeground(true);
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(sampler.calls, greaterThan(0));
      s.setTranslate(false);
      s.dispose();
    });

    test('captions need a model that hears audio', () async {
      final s = await make(ai: FakeAi(audio: false), sampler: CountingSampler());
      expect(s.canTranslate, isFalse);
      s.dispose();
    });
  });
}

extension on Station {
  Station copyUrl(String url) => Station(id: id, name: name, url: url, country: country, countryCode: countryCode, codec: codec);
}
