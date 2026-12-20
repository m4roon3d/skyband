import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/agent.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/taste.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

class TasteAi extends AiModel {
  TasteAi(this.reply);
  String reply;
  final prompts = <String>[];
  @override
  String get name => 'Taste';
  @override
  Future<String> ask(String system, String prompt, {int maxTokens = 500}) async {
    prompts.add(prompt);
    return reply;
  }

  @override
  Future<String> listen(Uint8List audio, String mime, String prompt) async => reply;
}

Station s(String id, String cc, {String tags = 'jazz'}) => Station(id: id, name: 'Station $id', url: 'https://x/$id', tags: tags, countryCode: cc, country: cc);

void main() {
  test('five picks spread across countries and skip what you know', () {
    final ranked = [s('a', 'FR'), s('b', 'FR'), s('c', 'BR'), s('d', 'JP'), s('known', 'US'), s('e', 'BR'), s('f', 'IN'), s('g', 'MX')];
    final five = pickFive(ranked, {'known'});
    expect(five.map((x) => x.id), ['a', 'c', 'd', 'f', 'g']);
    expect(pickFive([s('a', 'FR'), s('b', 'FR')], {}).length, 2, reason: 'fills from the same country when it must');
  });

  test('taste replies parse into a summary and a search', () {
    final r = parseTaste('{"summary":"You love late-night jazz.","tags":["bossa nova","jazz"],"languages":["portuguese"],"countries":["BR"]}')!;
    expect(r.summary, 'You love late-night jazz.');
    expect(r.plan.tags, ['bossa nova', 'jazz']);
    expect(r.plan.countries, ['BR']);
    expect(musicTags('Music,Jazz, smooth jazz ,fm'), ['jazz', 'smooth jazz']);
  });

  group('app', () {
    late FakePlayer player;
    late FakeApi api;
    late TasteAi ai;

    Future<AppState> make() async {
      player = FakePlayer();
      api = FakeApi();
      ai = TasteAi('');
      final st = AppState(api: api, player: player, store: await memoryStore(), ai: ai, random: Random(1));
      await st.init();
      return st;
    }

    test('your taste: the AI describes it, five new stations are kept for the week', () async {
      final app = await make();
      expect(app.tasteInput.isEmpty, isTrue);
      app.toggleFavorite(s('fav', 'IN', tags: 'jazz,lofi'));
      api.directory = [s('fav', 'IN', tags: 'jazz'), s('n1', 'BR', tags: 'bossa nova,jazz'), s('n2', 'FR', tags: 'jazz'), s('n3', 'JP', tags: 'jazz')];
      ai.reply = '{"summary":"You like mellow jazz and lofi.","tags":["jazz","bossa nova"],"countries":["BR"]}';
      await app.refreshTaste();
      expect(ai.prompts.single, contains('Saved stations: Station fav'));
      expect(app.tasteSummary, 'You like mellow jazz and lofi.');
      expect(app.toTry.map((x) => x.id), isNot(contains('fav')));
      expect(app.toTry, isNotEmpty);
      expect(app.tasteStale, isFalse);
      await app.refreshTaste();
      expect(ai.prompts, hasLength(1), reason: 'kept for the week');
    });

    test('song catcher: switching it on is remembered', () async {
      final app = await make();
      app.setSongCatcher(true);
      expect(app.songCatcher, isTrue);
      expect(app.store.getBool('skyband_catcher'), isTrue);
      await app.playFrom(app.stations, app.stations.first);
      player.status.add(PlayerStatus.playing);
      player.title.add('Geese - Taxes');
      await pumpEventQueue();
      expect(app.caughtToday, 1);
      app.setSongCatcher(false);
    });
  });
}
