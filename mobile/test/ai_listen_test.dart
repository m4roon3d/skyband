import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/agent.dart';
import 'package:skyband/services/ai_listen.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

class EarAi extends AiModel {
  EarAi(this.reply);
  String reply;
  final heard = <String>[];
  final mimes = <String>[];

  @override
  String get name => 'Ear';
  @override
  bool get hearsAudio => true;
  @override
  Future<String> ask(String system, String prompt, {int maxTokens = 500}) async => reply;
  @override
  Future<String> listen(Uint8List audio, String mime, String prompt) async {
    heard.add(prompt);
    mimes.add(mime);
    return reply;
  }
}

Station tagged(String id, String tags, {String name = ''}) => Station(id: id, name: name.isEmpty ? 'Station $id' : name, url: 'https://s.example/$id', tags: tags, codec: 'MP3', countryCode: 'IN', country: 'India');

void main() {
  group('parsers', () {
    test('what did I miss', () {
      final s = tagged('x', 'news');
      final r = parseCatchUp('```json\n{"language":"Persian","points":["Talk about the Tehran book fair","Weather: rain tonight"],"music":"A short folk song"}\n```', s, 5)!;
      expect(r.points, hasLength(2));
      expect(r.language, 'Persian');
      expect(r.music, 'A short folk song');
      expect(catchUpPrompt(s, 5), contains('last 5 minutes'));
    });

    test('song meaning keeps at most 4 lines', () {
      final r = parseSongMeaning('{"title":"Gole Sangam","artist":"Googoosh","language":"Persian","about":"A love song.",'
          '"lines":[{"original":"a","english":"A"},{"original":"b","english":"B"},{"original":"c","english":"C"},{"original":"d","english":"D"},{"original":"e","english":"E"}],"artistNote":"Iconic singer."}')!;
      expect(r.display, 'Googoosh — Gole Sangam');
      expect(r.lines, hasLength(4));
      expect(parseSongMeaning('nonsense'), isNull);
    });

    test('titles that mean a break', () {
      final s = tagged('x', 'pop', name: 'Radio Javan');
      expect(breakFromTitle('Googoosh - Gole Sangam', s), BreakKind.music);
      expect(breakFromTitle("adw_ad='true'", s), BreakKind.ad);
      expect(breakFromTitle('Commercial Break', s), BreakKind.ad);
      expect(breakFromTitle('Radio Javan', s), BreakKind.talk);
      expect(breakFromTitle('', s), BreakKind.unknown);
      expect(isTalkStation(tagged('y', 'news,talk')), isTrue);
      expect(isTalkStation(s), isFalse);
      expect(parseBreakCheck('{"kind":"ad"}'), BreakKind.ad);
      expect(parseBreakCheck('{"kind":"music"}'), BreakKind.music);
      expect(parseBreakCheck('{"kind":"talk"}'), BreakKind.talk);
    });
  });

  group('app', () {
    late FakePlayer player;
    late FakeApi api;
    late EarAi ai;

    Future<AppState> make() async {
      player = FakePlayer();
      api = FakeApi();
      ai = EarAi('');
      final s = AppState(api: api, player: player, store: await memoryStore(), ai: ai, random: Random(1));
      await s.init();
      return s;
    }

    test('what did I miss sends the rewind memory and keeps the summary', () async {
      final s = await make();
      await s.playFrom(s.stations, s.stations.first);
      expect(await s.whatDidIMiss(5), isNull, reason: 'no memory yet');
      expect(ai.heard, isEmpty);
      player.rewindInfo = const RewindInfo(available: Duration(minutes: 6), behind: Duration.zero);
      player.recent = RecentAudio(Uint8List(1000), 'audio/aac', const Duration(minutes: 5));
      ai.reply = '{"language":"English","points":["A","B"],"music":""}';
      final r = await s.whatDidIMiss(5);
      expect(r!.points, ['A', 'B']);
      expect(ai.mimes.single, 'audio/aac');
      expect(ai.heard.single, contains('last 5 minutes'));
      expect(s.catchUp, r);
    });

    test('song meaning prefers what you just heard', () async {
      final s = await make();
      await s.playFrom(s.stations, s.stations.first);
      player.rewindInfo = const RewindInfo(available: Duration(minutes: 1), behind: Duration.zero);
      player.recent = RecentAudio(Uint8List(100), 'audio/mp3', const Duration(seconds: 20));
      ai.reply = '{"title":"T","artist":"A","about":"About it","lines":[]}';
      final r = await s.explainSong();
      expect(r!.about, 'About it');
      expect(ai.mimes.single, 'audio/mp3');
    });

    test('skip ads: an ad title hops to a similar station, then comes back', () async {
      final s = await make();
      final home = tagged('home', 'persian,pop', name: 'Persian Vibe');
      api.directory = [tagged('alt1', 'persian,pop'), tagged('alt2', 'persian,pop')];
      await s.playFrom([home], home);
      player.status.add(PlayerStatus.playing);
      await flush();
      s.setAdSkip(true);
      player.title.add("adw_ad='true'");
      await pumpEventQueue();
      expect(s.current!.id, startsWith('alt'));
      expect(s.adNote, contains('Ad break on Persian Vibe'));
      player.status.add(PlayerStatus.playing);
      await flush();
      s.backFromHop();
      await pumpEventQueue();
      expect(s.current!.id, 'home');
      expect(s.adNote, isNull);
      s.setAdSkip(false);
    });

    test('skip ads leaves talk alone on talk stations, and ignores a station name until it has shown songs', () async {
      final s = await make();
      final news = tagged('bbc', 'news,talk', name: 'BBC World Service');
      api.directory = [tagged('alt1', 'news')];
      await s.playFrom([news], news);
      player.status.add(PlayerStatus.playing);
      await flush();
      s.setAdSkip(true);
      s.onBreak(BreakKind.talk);
      await pumpEventQueue();
      expect(s.current!.id, 'bbc');
      final music = tagged('mus', 'pop', name: 'Pop Hits');
      api.directory = [tagged('alt2', 'pop')];
      await s.playFrom([music], music);
      player.status.add(PlayerStatus.playing);
      await flush();
      player.title.add('Pop Hits');
      await pumpEventQueue();
      expect(s.current!.id, 'mus', reason: 'never showed a song, so its name means nothing');
      s.setAdSkip(false);
    });
  });
}
