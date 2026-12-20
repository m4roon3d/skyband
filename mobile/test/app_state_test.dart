import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/data/catalogue.dart';
import 'package:skyband/models/place.dart';
import 'package:skyband/services/ambient.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/station_probe.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

void main() {
  late FakeApi api;
  late FakePlayer player;

  late FakeMixer mixer;
  var clock = DateTime(2026, 12, 4, 21, 0);

  Future<AppState> make({Map<String, Object> seed = const {}, Locator? locate}) async {
    api = FakeApi();
    player = FakePlayer();
    mixer = FakeMixer();
    final s = AppState(api: api, player: player, store: await memoryStore(seed), ambient: mixer, random: Random(1), clock: () => clock, locate: locate);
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

  group('journeys', () {
    test('pickDestination prefers countries not yet stamped, never the current one', () async {
      final s = await make();
      for (var i = 0; i < 30; i++) {
        final p = s.pickDestination();
        expect(p.country, isNot('India'));
      }
    });

    test('Spin moves the place, records the flight arc and keeps playback off', () async {
      final s = await make();
      final seq = s.moveSeq;
      await s.spin();
      expect(s.place.city, isNot('Bengaluru'));
      expect(s.flightFrom!.city, 'Bengaluru');
      expect(s.moveSeq, seq + 1);
      expect(s.scope, Scope.city);
      expect(player.log, isEmpty);
    });

    test('Follow the Night and Golden Hour tune in and start playing', () async {
      final s = await make();
      await s.followTheNight();
      expect(s.vibe, isTrue);
      expect(player.log, contains('play'));
      player.log.clear();
      await s.goldenHour();
      expect(player.log, contains('play'));
    });

    test('a mood loads worldwide by tag and plays; picking a scope leaves it', () async {
      final s = await make();
      await s.tuneMood(moods.first);
      expect(s.activeMood!.id, 'focus');
      expect(player.log, contains('play'));
      await s.setScope(Scope.country);
      expect(s.activeMood, isNull);
    });
  });

  group('World Tour', () {
    test('starts, counts down 45 s per stop, moves on, and Stay here keeps the music', () {
      fakeAsync((fa) {
        late AppState s;
        make().then((v) => s = v);
        fa.flushMicrotasks();
        s.startTour();
        fa.flushMicrotasks();
        expect(s.tourActive, isTrue);
        expect(s.tourRoute.first.city, 'Bengaluru');
        final first = s.place;
        expect(first.city, isNot('Bengaluru'));
        player.status.add(PlayerStatus.playing);
        fa.flushMicrotasks();
        fa.elapse(const Duration(seconds: 10));
        expect(s.tourSecondsLeft, 35);
        fa.elapse(const Duration(seconds: 36));
        expect(s.place, isNot(first));
        expect(s.tourRoute.length, 3);
        s.stopTour();
        expect(s.tourActive, isFalse);
        expect(player.log.last, isNot('pause'));
        player.status.add(PlayerStatus.paused);
        fa.flushMicrotasks();
      });
    });

    test('End tour pauses the radio', () async {
      final s = await make();
      await s.startTour();
      s.stopTour(stopAudio: true);
      expect(player.log.last, 'pause');
      expect(s.tourActive, isFalse);
    });

    test('tapping the map ends a tour', () async {
      final s = await make();
      await s.startTour();
      await s.tuneTo(10, 10);
      expect(s.tourActive, isFalse);
      expect(s.place.city, 'Dropped pin');
    });
  });

  group('passport + stats', () {
    test('playing a station stamps its country once and persists', () async {
      final s = await make();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      await flush();
      expect(s.passport.map((p) => p.country), ['India']);
      expect(s.verified, contains('a'));
      player.status.add(PlayerStatus.paused);
      await flush();
      final again = AppState(api: FakeApi(), player: FakePlayer(), store: s.store);
      await again.init();
      expect(again.passport.single.countryCode, 'IN');
    });

    test('listening time adds up per day, week, station and country', () async {
      final s = await make();
      await s.playFrom(s.stations, s.stations.first);
      s.recordListening(600);
      s.recordListening(3000);
      expect(s.listenedToday, 3600);
      expect(s.listenedWeek, 3600);
      expect(s.statsCountries['India'], 3600);
      expect(s.topStations.single.seconds, 3600);
      expect(AppState.formatListen(3600), '1h 00m');
      expect(AppState.formatListen(30), '<1m');
      expect(AppState.formatListen(0), '0m');
    });

    test('listening stats are saved once a minute and on pause, not every tick', () async {
      final s = await make();
      await s.playFrom(s.stations, s.stations.first);
      for (var i = 0; i < 5; i++) {
        s.recordListening(10);
      }
      expect(s.store.getJson('skyband_stats'), isNull);
      s.recordListening(10);
      expect((s.store.getJson('skyband_stats') as Map)['total'], 60);
      s.recordListening(10);
      s.setForeground(false);
      expect((s.store.getJson('skyband_stats') as Map)['total'], 70);
    });
  });

  group('alarm', () {
    test('rings at the set time and plays; a long-missed alarm only tells you', () async {
      clock = DateTime(2026, 12, 4, 21, 0);
      final s = await make();
      s.setAlarm(6, 30);
      expect(s.alarmAt, DateTime(2026, 12, 5, 6, 30));
      clock = DateTime(2026, 12, 5, 6, 31);
      s.alarmTick();
      await flush();
      expect(s.alarmAt, isNull);
      expect(player.log, contains('play'));

      clock = DateTime(2026, 12, 5, 7, 0);
      s.setAlarm(7, 30);
      clock = DateTime(2026, 12, 5, 9, 0);
      player.log.clear();
      s.alarmTick();
      expect(player.log, isEmpty);
      expect(s.takeMessage(), contains('missed'));
      clock = DateTime(2026, 12, 4, 21, 0);
    });
  });

  group('appearance + filters + ambient', () {
    test('theme, font, follow-the-sun and default map view persist', () async {
      final s = await make();
      s.setTheme('onyx');
      s.setFont('mono');
      s.setDefaultMapView(MapView.satellite);
      s.setShading(false);
      expect(s.palette.id, 'onyx');
      final again = AppState(api: FakeApi(), player: FakePlayer(), store: s.store, clock: () => DateTime(2026, 12, 4, 12));
      await again.init();
      expect(again.palette.id, 'onyx');
      expect(again.font.id, 'mono');
      expect(again.mapView, MapView.satellite);
      expect(again.shading, isFalse);
      again.setFollowSun(true);
      expect(again.palette.id, 'daylight'); // noon
      clock = DateTime(2026, 12, 4, 23);
      s.setFollowSun(true);
      expect(s.palette.id, 'midnight');
      clock = DateTime(2026, 12, 4, 21, 0);
    });

    test('Near me: spinner while locating, then tunes to the place found', () async {
      final gate = Completer<({double lat, double lng})?>();
      final s = await make(locate: () => gate.future);
      api.reverse = const Place(city: 'Mysuru', country: 'India', lat: 12.3, lng: 76.6);
      final done = s.useMyLocation();
      expect(s.locating, isTrue);
      expect(await s.useMyLocation(), isFalse, reason: 'a second tap while searching is ignored');
      gate.complete((lat: 12.3, lng: 76.6));
      expect(await done, isTrue);
      expect(s.locating, isFalse);
      expect(s.place.city, 'Mysuru');
    });

    test('Near me: says why when location is off or blocked, and when there is no fix', () async {
      final s = await make(locate: () async => throw const LocationIssue('Location is off. Turn it on, then tap Near me again.'));
      expect(await s.useMyLocation(), isFalse);
      expect(s.takeMessage(), contains('Location is off'));
      expect(s.locating, isFalse);
      final t = await make(locate: () async => null);
      expect(await t.useMyLocation(), isFalse);
      expect(t.takeMessage(), contains('Couldn’t find your location'));
    });

    test('retired themes (Aurora, Saffron) open as Midnight', () async {
      for (final old in ['aurora', 'saffron']) {
        final s = await make(seed: {'skyband_theme': old});
        expect(s.themeId, 'midnight');
        expect(s.palette.id, 'midnight');
      }
      final s = await make();
      s.setTheme('saffron');
      expect(s.themeId, 'midnight');
    });

    test('genre, sort and reset', () async {
      final s = await make();
      api.local = [
        st('j', name: 'Jazz Club', clicks: 5),
        st('p', name: 'Pop Hits', clicks: 900),
      ];
      await s.loadStations();
      s.setGenre('jazz');
      expect(s.visibleStations.map((x) => x.id), ['j']);
      s.setGenre('all');
      s.setSort(SortMode.popular);
      expect(s.visibleStations.first.id, 'p');
      expect(s.filtersActive, isTrue);
      s.resetFilters();
      expect(s.filtersActive, isFalse);
    });

    test('ambient levels go to the mixer; the sleep timer silences them too', () {
      fakeAsync((fa) {
        late AppState s;
        make().then((v) => s = v);
        fa.flushMicrotasks();
        s.setAmbient(AmbientLayer.rain, 0.3);
        expect(mixer.levels[AmbientLayer.rain], 0.3);
        expect(s.ambientOn, isTrue);
        s.setSleepTimer(const Duration(minutes: 15));
        fa.elapse(const Duration(minutes: 16));
        expect(mixer.stopped, isTrue);
        expect(s.ambientOn, isFalse);
      });
    });
  });

  group('dropouts after a station has played', () {
    test('buffering mid-stream never skips; it reconnects to the same station after 25 s', () {
      fakeAsync((fa) {
        late AppState s;
        make().then((v) => s = v);
        fa.flushMicrotasks();
        s.playFrom(s.stations, s.stations.first);
        fa.flushMicrotasks();
        player.status.add(PlayerStatus.playing);
        fa.flushMicrotasks();
        player.status.add(PlayerStatus.loading); // the stream hiccups
        fa.flushMicrotasks();
        expect(s.reconnecting, isTrue);
        fa.elapse(const Duration(seconds: 20));
        expect(player.log, isNot(contains('next')));
        expect(s.failed, isEmpty);
        fa.elapse(const Duration(seconds: 6));
        expect(player.log.where((l) => l == 'load a').length, 2, reason: 'reloaded the same station');
        expect(s.current!.id, 'a');
        player.status.add(PlayerStatus.playing);
        fa.flushMicrotasks();
        expect(s.reconnecting, isFalse);
        player.status.add(PlayerStatus.paused);
        fa.flushMicrotasks();
      });
    });

    test('an error after playing reconnects (twice at most), then stops without skipping', () async {
      final s = await make();
      await s.playFrom(s.stations, s.stations.first);
      await flush();
      player.status.add(PlayerStatus.playing);
      await flush();
      for (var i = 0; i < 3; i++) {
        player.status.add(PlayerStatus.error);
        await flush();
      }
      expect(player.log.where((l) => l == 'load a').length, 3);
      expect(player.log, isNot(contains('next')));
      expect(player.log.last, 'stop');
      expect(s.current!.id, 'a');
      expect(s.takeMessage(), contains('Lost the signal'));
    });

    test('a new station starts with a clean slate: dead-on-arrival is still skipped', () {
      fakeAsync((fa) {
        late AppState s;
        make().then((v) => s = v);
        fa.flushMicrotasks();
        s.playFrom(s.stations, s.stations.first);
        fa.flushMicrotasks();
        player.status.add(PlayerStatus.playing);
        fa.flushMicrotasks();
        s.playFrom(s.stations, s.stations[1]); // user picks another station that never starts
        fa.flushMicrotasks();
        fa.elapse(const Duration(seconds: 13));
        expect(s.failed, contains('b'));
        expect(s.current!.id, 'c');
      });
    });
  });

  group('stale events', () {
    test('a stray "loading" while audio is really playing never skips or sticks on Tuning', () {
      fakeAsync((fa) {
        late AppState s;
        make().then((v) => s = v);
        fa.flushMicrotasks();
        s.playFrom(s.stations, s.stations.first);
        fa.flushMicrotasks();
        player.engine = PlayerStatus.playing;
        player.status.add(PlayerStatus.playing);
        fa.flushMicrotasks();
        player.status.add(PlayerStatus.loading); // the stray event seen on a real device
        fa.flushMicrotasks();
        fa.elapse(const Duration(seconds: 3));
        expect(s.status, PlayerStatus.playing, reason: 'watchdog corrects the label');
        fa.elapse(const Duration(seconds: 40));
        expect(player.log, isNot(contains('next')));
        expect(player.log.where((l) => l.startsWith('load')).length, 1);
        expect(s.failed, isEmpty);
        player.engine = PlayerStatus.paused;
        player.status.add(PlayerStatus.paused);
        fa.flushMicrotasks();
      });
    });

    test('a station that never makes a sound is still skipped after 12 s', () {
      fakeAsync((fa) {
        late AppState s;
        make().then((v) => s = v);
        fa.flushMicrotasks();
        s.playFrom(s.stations, s.stations.first);
        fa.flushMicrotasks();
        player.engine = PlayerStatus.loading;
        fa.elapse(const Duration(seconds: 13));
        expect(s.failed, contains('a'));
        expect(s.current!.id, 'b');
      });
    });
  });

  group('quick wins', () {
    test('sleep timer fades the volume out over the last 30 s, then pauses and restores it', () {
      fakeAsync((fa) {
        late AppState s;
        make().then((v) => s = v);
        fa.flushMicrotasks();
        s.setSleepTimer(const Duration(minutes: 10));
        fa.elapse(const Duration(minutes: 9, seconds: 29));
        expect(player.volumes, isEmpty);
        fa.elapse(const Duration(seconds: 15));
        expect(player.volumes.last, lessThan(1));
        expect(player.volumes.last, greaterThan(0));
        expect(player.log, isNot(contains('pause')));
        fa.elapse(const Duration(seconds: 20));
        fa.flushMicrotasks();
        expect(player.log, contains('pause'));
        expect(player.volumes.last, 1, reason: 'volume back for next time');
        expect(s.sleepAt, isNull);
      });
    });

    test('turning the timer off mid-fade puts the volume back', () {
      fakeAsync((fa) {
        late AppState s;
        make().then((v) => s = v);
        fa.flushMicrotasks();
        s.setSleepTimer(const Duration(minutes: 1));
        fa.elapse(const Duration(seconds: 45));
        s.setSleepTimer(null);
        fa.flushMicrotasks();
        expect(player.volumes.last, 1);
        fa.elapse(const Duration(minutes: 2));
        expect(player.log, isNot(contains('pause')));
      });
    });

    test('"after this song" waits for the next title, then fades out', () {
      fakeAsync((fa) {
        late AppState s;
        make().then((v) => s = v);
        fa.flushMicrotasks();
        s.setSleepAfterSong();
        expect(s.sleepAfterSong, isFalse, reason: 'no song on the air yet');
        s.playFrom(s.stations, s.stations.first);
        fa.flushMicrotasks();
        player.status.add(PlayerStatus.playing);
        player.title.add('Geese - Taxes');
        fa.flushMicrotasks();
        s.setSleepAfterSong();
        expect(s.sleepAfterSong, isTrue);
        player.title.add('Geese - Taxes');
        fa.elapse(const Duration(seconds: 30));
        expect(player.log, isNot(contains('pause')));
        player.title.add('Big Thief - Vampire Empire');
        fa.elapse(const Duration(seconds: 10));
        expect(player.log, contains('pause'));
        expect(s.sleepAfterSong, isFalse);
      });
    });

    test('a pasted stream is saved, pinned to the map place, and listed with the stations there', () async {
      final s = await make();
      final st = s.addCustomStation(const ProbedStream(url: 'https://pv.example/live', name: 'Persian Vibe', codec: 'MP3', bitrate: 192), genre: 'Persian');
      expect(st.isCustom, isTrue);
      expect(st.name, 'Persian Vibe');
      expect(st.tags, 'persian');
      expect(st.countryCode, 'IN');
      expect(st.hasGeo, isTrue);
      expect(s.favorites.first, st);
      expect(s.stations.first, st);
      await s.loadStations();
      expect(s.stations.first, st, reason: 'still on the map after a reload');
      final again = s.addCustomStation(const ProbedStream(url: 'https://pv.example/live'), name: 'PV', pinHere: false);
      expect(s.favorites.where((f) => f.isCustom).length, 1, reason: 'same link replaces, not duplicates');
      expect(again.hasGeo, isFalse);
    });

    test('rewind goes back from where you are, forward, and back to live; the setting reaches the player', () async {
      final s = await make();
      expect(s.rewind, isNull);
      await s.rewindBy(const Duration(seconds: 30));
      expect(player.seeks, isEmpty, reason: 'nothing to rewind');
      player.rewindInfo = const RewindInfo(available: Duration(minutes: 5), behind: Duration.zero);
      await s.rewindBy(const Duration(seconds: 30));
      await s.rewindBy(const Duration(seconds: 30));
      await s.forwardBy(const Duration(seconds: 30));
      await s.goLive();
      expect(player.seeks, const [Duration(seconds: 30), Duration(seconds: 60), Duration(seconds: 30), Duration.zero]);
      s.setRewindOn(false);
      expect(player.rewindOn, isFalse);
      expect(s.store.getBool('skyband_rewind'), isFalse);
    });
  });
}
