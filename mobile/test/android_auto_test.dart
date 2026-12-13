import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/services/ambient.dart';
import 'package:skyband/services/media_session.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(AppState, FakePlayer, SkybandAudioHandler)> setUp() async {
    final player = FakePlayer();
    final s = AppState(api: FakeApi(), player: player, store: await memoryStore());
    await s.init();
    final h = SkybandAudioHandler()..car = s;
    return (s, player, h);
  }

  test('the car sees skyband’s lists, with Saved and Recent only once they have stations', () async {
    final (s, _, h) = await setUp();
    var root = await h.getChildren(AudioService.browsableRootId);
    expect(root.map((m) => m.title), ['Featured', 'Around ${s.place.city}']);
    expect(root.every((m) => !m.playable!), isTrue);

    s.toggleFavorite(s.stations.first);
    await s.playFrom(s.stations, s.stations[1]);
    root = await h.getChildren(AudioService.browsableRootId);
    expect(root.map((m) => m.id), containsAllInOrder(['saved', 'recent', 'featured', 'nearby']));

    final saved = await h.getChildren('saved');
    expect(saved.single.id, 'saved/${s.stations.first.id}');
    expect(saved.single.playable, isTrue);
    expect(saved.single.title, s.stations.first.name);
    expect((await h.getChildren('nearby')).length, s.visibleStations.length);
    s.dispose();
  });

  test('picking a station in the car plays it with its list as the queue', () async {
    final (s, player, h) = await setUp();
    await h.playFromMediaId('nearby/${s.stations[2].id}');
    expect(s.current, s.stations[2]);
    expect(player.queue, s.visibleStations);
    s.dispose();
  });

  test('continue listening offers the last station', () async {
    final (s, _, h) = await setUp();
    expect(await h.getChildren(AudioService.recentRootId), isEmpty);
    await s.playFrom(s.stations, s.stations.first);
    final r = await h.getChildren(AudioService.recentRootId);
    expect(r.single.title, s.stations.first.name);
    s.dispose();
  });

  test('voice search plays your own station first; an empty request resumes', () async {
    final (s, player, h) = await setUp();
    s.toggleFavorite(s.stations[1]);
    await h.playFromSearch(s.stations[1].name.toLowerCase());
    expect(s.current, s.stations[1]);
    final found = await h.search(s.stations[2].name);
    expect(found.first.id, 'search/${s.stations[2].id}');
    await h.playFromMediaId(found.first.id);
    expect(s.current, s.stations[2]);

    await player.pause();
    player.status.add(PlayerStatus.paused);
    await flush();
    await h.playFromSearch('');
    expect(player.log.last, 'play');
    s.dispose();
  });

  test('swiping skyband away from recents stops it, even while playing', () async {
    final (s, player, h) = await setUp();
    h.onCommand = s.handleRemote;
    await s.playFrom(s.stations, s.stations.first);
    player.status.add(PlayerStatus.playing);
    await flush();
    s.setAmbient(AmbientLayer.values.first, 0.5);
    s.setSleepTimer(const Duration(minutes: 30));
    await h.onTaskRemoved();
    expect(player.log.last, 'stop');
    expect(s.ambientOn, isFalse);
    expect(s.sleepAt, isNull);
  });
}
