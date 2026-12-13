@Tags(['screens'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skyband/app.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/state/app_state.dart';
import 'package:skyband/ui/globe.dart';
import 'package:skyband/ui/now_playing.dart';

import '../fakes.dart';

/// Renders the main screens to PNGs (CI only, for eyeballing the layout). Text renders as blocks in tests.
void main() {
  Future<(AppState, FakePlayer)> boot(WidgetTester tester, {String theme = 'midnight', MapView view = MapView.globe}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(LandData.load);
    final api = FakeApi()
      ..local = [
        for (var i = 0; i < 12; i++)
          Station(id: 's$i', name: 'Station $i', url: 'https://x/$i.mp3', country: 'India', countryCode: 'IN', codec: 'MP3', bitrate: 128, clicks: 300 - i * 20, lat: 12.97 + (i % 4) * 2.1 - 3, lng: 77.6 + (i ~/ 4) * 2.4 - 2),
      ];
    final player = FakePlayer();
    final s = AppState(api: api, player: player, store: await memoryStore(), clock: () => DateTime.utc(2026, 12, 4, 15, 30));
    await tester.pumpWidget(SkybandApp(state: s));
    await s.init();
    s.setTheme(theme);
    s.setMapView(view);
    await tester.pumpAndSettle();
    return (s, player);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  }

  testWidgets('map globe midnight', (t) async {
    await boot(t);
    await shot(t, '1-globe-midnight');
  });
  testWidgets('map flat', (t) async {
    await boot(t, view: MapView.flat);
    await shot(t, '2-flat');
  });
  testWidgets('globe daylight', (t) async {
    await boot(t, theme: 'daylight');
    await shot(t, '3-globe-daylight');
  });
  testWidgets('tour', (t) async {
    final (s, p) = await boot(t, theme: 'dial');
    await t.tap(find.byKey(const Key('start-tour')));
    await t.pump(const Duration(seconds: 2));
    p.status.add(PlayerStatus.playing);
    await t.pump(const Duration(seconds: 2));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/4-tour-dial.png'));
    s.stopTour(silent: true);
    p.status.add(PlayerStatus.paused);
    await t.pump(const Duration(seconds: 5));
  });
  testWidgets('discover', (t) async {
    final (s, _) = await boot(t, theme: 'mist');
    s.setTab(1);
    await shot(t, '5-discover-mist');
  });
  testWidgets('now playing', (t) async {
    final (s, p) = await boot(t);
    await s.playFrom(s.stations, s.stations.first);
    p.status.add(PlayerStatus.playing);
    await t.pump();
    await t.pump();
    showNowPlaying(t.element(find.byType(Scaffold).first));
    await t.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/6-now-playing.png'));
    p.status.add(PlayerStatus.paused);
    await t.pump(const Duration(seconds: 5));
  });
  testWidgets('library', (t) async {
    final (s, _) = await boot(t);
    s.setTab(2);
    await shot(t, '7-library');
  });
  for (final theme in ['midnight', 'onyx', 'dial']) {
    testWidgets('appearance $theme', (t) async {
      final (s, _) = await boot(t, theme: theme);
      s.setTab(2);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('open-appearance')));
      await t.pumpAndSettle();
      await shot(t, '8-appearance-$theme');
    });
  }
}
