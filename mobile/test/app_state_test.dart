import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/models/place.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

void main() {
  late FakeApi api;
  late FakePlayer player;

  Future<AppState> make({Map<String, Object> seed = const {}}) async {
    api = FakeApi();
    player = FakePlayer();
    final s = AppState(api: api, player: player, store: await memoryStore(seed));
    await s.init();
    return s;
  }

  test('starts in Bengaluru, Nearby, with stations loaded and nothing playing', () async {
    final s = await make();
    expect(s.place.city, 'Bengaluru');
    expect(s.scope, Scope.nearby);
    expect(s.stationsStatus, LoadStatus.ready);
    expect(s.stations.length, 3);
    expect(player.log, isEmpty);
  });

  test('offline falls back to Featured so the dial is never empty', () async {
    final s = await make();
    api.down = true;
    await s.loadStations();
    expect(s.stationsStatus, LoadStatus.error);
    expect(s.stations, s.featured);
  });

  test('playFrom loads the list as the queue and records the log', () async {
    final s = await make();
    await s.playFrom(s.stations, s.stations[1]);
    expect(player.log, ['load b', 'play']);
    expect(s.current!.id, 'b');
    expect(s.recent.first.id, 'b');
    expect(s.isBusy, isTrue);
  });

  test('next from the lock screen updates the current station', () async {
    final s = await make();
    await s.playFrom(s.stations, s.stations.first);
    await s.next();
    await flush();
    expect(s.current!.id, 'b');
  });

  test('a dead stream is marked failed and skipped after 12 s', () {
    fakeAsync((fa) {
      late AppState s;
      make().then((v) => s = v);
      fa.flushMicrotasks();
      s.playFrom(s.stations, s.stations.first);
      fa.flushMicrotasks();
      fa.elapse(const Duration(seconds: 13));
      expect(s.failed, contains('a'));
      expect(s.current!.id, 'b');
      expect(player.log, contains('next'));
    });
  });

  test('a stream error at the end of the queue stops instead of skipping', () async {
    final s = await make();
    await s.playFrom(s.stations, s.stations.last);
    await flush();
    player.status.add(PlayerStatus.error);
    await flush();
    expect(s.failed, contains('c'));
    expect(player.log.last, 'stop');
  });

  test('auto-skip off: no skip', () async {
    final s = await make();
    s.setAutoSkip(false);
    await s.playFrom(s.stations, s.stations.first);
    await flush();
    player.status.add(PlayerStatus.error);
    await flush();
    expect(s.failed, contains('a'));
    expect(player.log, isNot(contains('next')));
  });

  test('favourites persist across restarts', () async {
    final s = await make();
    s.toggleFavorite(s.stations.first);
    await Future<void>.delayed(Duration.zero);
    final again = AppState(api: FakeApi(), player: FakePlayer(), store: s.store);
    await again.init();
    expect(again.favorites.map((f) => f.id), ['a']);
    again.toggleFavorite(again.favorites.first);
    expect(again.favorites, isEmpty);
  });

  test('remembers last place, scope and station but never autoplays', () async {
    final s = await make();
    await s.setPlace(const Place(city: 'Tokyo', country: 'Japan', countryCode: 'JP', lat: 35.6, lng: 139.7), withScope: Scope.country);
    await s.playFrom(s.stations, s.stations.first);
    await Future<void>.delayed(Duration.zero);
    final p2 = FakePlayer();
    final again = AppState(api: FakeApi(), player: p2, store: s.store);
    await again.init();
    expect(again.place.city, 'Tokyo');
    expect(again.scope, Scope.country);
    expect(again.current!.id, 'a');
    expect(p2.log, isEmpty);
  });

  test('AIR loads once and retries after an error', () async {
    final s = await make();
    api.down = true;
    await s.loadAir();
    expect(s.airStatus, LoadStatus.error);
    api.down = false;
    await s.loadAir();
    expect(s.airStatus, LoadStatus.ready);
    expect(s.air.length, 2);
    await s.loadAir();
    expect(api.airCalls, 2);
  });

  test('AIR search shortcut', () {
    for (final q in ['AIR', 'air', 'akashvani', 'All India Radio', ' Vividh Bharati ']) {
      expect(AppState.isAirShortcut(q), isTrue, reason: q);
    }
    expect(AppState.isAirShortcut('airport jazz'), isFalse);
  });

  test('typing a place flies there', () async {
    final s = await make();
    expect(await s.goToPlace('Mysuru'), isTrue);
    expect(s.place.city, 'Mysuru');
    expect(await s.goToPlace('nowhere-at-all'), isFalse);
  });

  test('band filter and failed-last ordering', () async {
    final s = await make();
    s.failed.add('a');
    expect(s.filtered(s.stations).last.id, 'a');
    s.setBand(BandFilter.am);
    expect(s.filtered(s.stations), isEmpty);
  });

  test('share link matches the web app format', () async {
    final s = await make();
    final url = s.shareUrl(s.stations.first);
    expect(url, startsWith('https://m4roon3d.github.io/skyband/#'));
    final p = Uri.splitQueryString(url.split('#').last);
    expect(p['u'], 'a');
    expect(p['c'], 'Bengaluru');
    expect(p['cc'], 'IN');
    expect(p['la'], '12.972');
  });

  test('sleep timer pauses playback', () {
    fakeAsync((fa) {
      late AppState s;
      make().then((v) => s = v);
      fa.flushMicrotasks();
      s.setSleepTimer(const Duration(minutes: 15));
      expect(s.sleepAt, isNotNull);
      fa.elapse(const Duration(minutes: 15, seconds: 1));
      expect(player.log, contains('pause'));
      expect(s.sleepAt, isNull);
    });
  });
}
