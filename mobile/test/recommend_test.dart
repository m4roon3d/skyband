import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/recommend.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

Station s(String id, {String tags = '', String lang = '', String cc = 'IN', int clicks = 100, bool ok = true, String? name}) => Station(
      id: id,
      name: name ?? 'Station $id',
      url: 'https://x.test/$id',
      tags: tags,
      language: lang,
      countryCode: cc,
      clicks: clicks,
      lastCheckOk: ok,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('tags are normalised and generic ones dropped', () {
    expect(tagsOf(s('a', tags: 'Radio, FM, Hip-Hop, RnB, music, Lofi')), ['hip hop', 'r&b', 'lo-fi']);
  });

  group('taste profile', () {
    test('saved stations and listening time count more than one listen', () {
      final jazz = s('j', tags: 'jazz', lang: 'english', cc: 'US');
      final carnatic = s('c', tags: 'carnatic', lang: 'tamil');
      final p = TasteProfile.from(favorites: [carnatic], recent: [jazz, carnatic], secondsById: {'c': 7200});
      expect(TasteProfile.top(p.tags, 1), ['carnatic']);
      expect(TasteProfile.top(p.languages, 1), ['tamil']);
      expect(p.queries().first, {'tag': 'carnatic', 'limit': '60'});
      expect(p.queries().any((q) => q['tag'] == 'carnatic' && q['language'] == 'tamil'), isTrue);
    });

    test('nothing played means nothing to suggest', () {
      final p = TasteProfile.from(favorites: [], recent: []);
      expect(p.isEmpty, isTrue);
      expect(rankSuggestions(p, [s('x', tags: 'jazz')]), isEmpty);
    });
  });

  group('ranking', () {
    final liked = s('liked', tags: 'jazz,smooth jazz', lang: 'english', cc: 'US', name: 'Smooth Jazz 24');
    final profile = TasteProfile.from(favorites: [liked], recent: [liked]);

    test('shared genre beats popularity, and the reason names the station you like', () {
      final r = rankSuggestions(profile, [
        s('pop', tags: 'pop,top 40', lang: 'english', cc: 'US', clicks: 90000),
        s('jazz2', tags: 'jazz', lang: 'french', cc: 'FR', clicks: 50),
      ]);
      expect(r.first.station.id, 'jazz2');
      expect(r.first.reason, 'Jazz, like Smooth Jazz 24');
    });

    test('skips what you know, broken, duplicates by name, and unrelated stations', () {
      final r = rankSuggestions(
        profile,
        [
          s('liked', tags: 'jazz'),
          s('dup1', tags: 'jazz', name: 'Jazz FM'),
          s('dup2', tags: 'jazz', name: 'JAZZ-FM'),
          s('dead', tags: 'jazz', ok: false),
          s('failed', tags: 'jazz'),
          s('metal', tags: 'metal', lang: 'german', cc: 'DE'),
          s('same-name', tags: 'jazz', name: 'Smooth Jazz 24!'),
        ],
        failedIds: {'failed'},
      );
      expect(r.map((x) => x.station.id), ['dup1']);
    });

    test('keeps the list varied: at most a few from one country', () {
      final many = [for (var i = 0; i < 10; i++) s('us$i', tags: 'jazz', cc: 'US'), s('br', tags: 'jazz', cc: 'BR')];
      final r = rankSuggestions(profile, many, perCountry: 3);
      expect(r.where((x) => x.station.countryCode == 'US').length, 3);
      expect(r.map((x) => x.station.id), contains('br'));
    });

    test('same language counts even without a shared genre', () {
      final tamil = TasteProfile.from(favorites: [s('t', lang: 'tamil')], recent: []);
      final r = rankSuggestions(tamil, [s('t2', lang: 'Tamil', tags: 'talk')]);
      expect(r.single.reason, 'More in Tamil');
    });
  });

  group('AppState', () {
    test('For you comes from saved and played stations, without them in it', () async {
      final api = FakeApi();
      final state = AppState(api: api, player: FakePlayer(), store: await memoryStore());
      await state.init();
      await state.loadSuggestions();
      expect(state.canSuggest, isFalse);
      expect(state.suggestions, isEmpty);
      expect(api.searches, isEmpty, reason: 'no searching without a taste');

      final fav = s('fav', tags: 'carnatic', lang: 'tamil');
      state.toggleFavorite(fav);
      api.directory = [fav, s('n1', tags: 'carnatic,classical', lang: 'tamil'), s('n2', tags: 'news', lang: 'hindi')];
      await state.loadSuggestions();
      expect(api.searches, isNotEmpty);
      expect(state.suggestionsStatus, LoadStatus.ready);
      expect(state.suggestions.map((x) => x.station.id), ['n1']);

      // Loaded once per session unless refreshed.
      final n = api.searches.length;
      await state.loadSuggestions();
      expect(api.searches.length, n);
      await state.loadSuggestions(force: true);
      expect(api.searches.length, greaterThan(n));
      state.dispose();
    });

    test('More like this uses just that station', () async {
      final api = FakeApi()..directory = [s('m1', tags: 'lo-fi', cc: 'DE'), s('m2', tags: 'metal')];
      final state = AppState(api: api, player: FakePlayer(), store: await memoryStore());
      await state.init();
      final r = await state.similarTo(s('x', tags: 'lofi,chill'));
      expect(r.map((e) => e.station.id), ['m1']);
      state.dispose();
    });
  });
}
