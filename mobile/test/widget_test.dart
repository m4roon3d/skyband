import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skyband/app.dart';
import 'package:skyband/data/catalogue.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/backup.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

void main() {
  Future<(AppState, FakePlayer)> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final player = FakePlayer();
    final state = AppState(api: FakeApi(), player: player, store: await memoryStore(), clock: () => DateTime(2026, 12, 4, 21));
    await tester.pumpWidget(SkybandApp(state: state, showMap: false));
    await state.init();
    await tester.pumpAndSettle();
    return (state, player);
  }

  /// Settle playback so no stall / stats timers outlive the test.
  Future<void> stopPlayback(WidgetTester tester, FakePlayer player) async {
    player.status.add(PlayerStatus.paused);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3)); // let any toast expire
    await tester.pumpAndSettle();
  }

  testWidgets('map home: brand, journeys, five scopes and the station sheet', (tester) async {
    await pumpApp(tester);
    expect(find.text('skyband'), findsOneWidget);
    expect(find.text('World Tour'), findsOneWidget);
    expect(find.text('Spin'), findsOneWidget);
    expect(find.text('Follow the Night'), findsOneWidget);
    for (final s in ['Nearby', 'City', 'State']) {
      expect(find.text(s), findsWidgets, reason: s);
    }
    // Country and World are further along the scrollable scope row.
    await tester.drag(find.text('State'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('World'), findsOneWidget);
    for (final v in ['Globe', 'Flat', 'Street', 'Satellite']) {
      expect(find.text(v), findsOneWidget, reason: v);
    }
    expect(find.text('Station a'), findsOneWidget);
    expect(find.byKey(const Key('mini-player')), findsNothing);
  });

  testWidgets('tapping a station shows the player bar; it opens Now Playing', (tester) async {
    final (state, player) = await pumpApp(tester);
    await tester.tap(find.text('Station b'));
    await tester.pump();
    expect(find.byKey(const Key('mini-player')), findsOneWidget);
    expect(player.log, ['load b', 'play']);
    player.status.add(PlayerStatus.playing);
    await tester.pump();
    await tester.pump();
    expect(state.passport.single.country, 'India');
    await tester.tap(find.byKey(const Key('mini-player')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Ambient mixer'), 300, scrollable: find.ancestor(of: find.byKey(const Key('ai-panel')), matching: find.byType(Scrollable)).first);
    expect(find.text('Ambient mixer'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Auto-skip dead streams'), 300, scrollable: find.ancestor(of: find.byKey(const Key('ai-panel')), matching: find.byType(Scrollable)).first);
    expect(find.text('Auto-skip dead streams'), findsOneWidget);
    await stopPlayback(tester, player);
  });

  testWidgets('swiping the cover changes station; a small drag doesn’t', (tester) async {
    final (_, player) = await pumpApp(tester);
    await tester.tap(find.text('Station b'));
    await tester.pump();
    player.status.add(PlayerStatus.playing);
    await tester.pump();
    await tester.tap(find.byKey(const Key('mini-player')));
    await tester.pumpAndSettle();
    final art = find.byKey(const Key('art-swipe'));
    Future<void> settle() async {
      await tester.pump(); // starts the spring-back
      await tester.pump(const Duration(milliseconds: 300)); // the cover is back in place
      player.status.add(PlayerStatus.playing);
      await tester.pump();
    }

    await tester.drag(art, const Offset(-200, 0));
    expect(player.log.last, 'next');
    await settle();
    await tester.drag(art, const Offset(200, 0));
    expect(player.log.last, 'previous');
    await settle();
    final before = player.log.length;
    await tester.timedDrag(art, const Offset(-30, 0), const Duration(milliseconds: 600));
    await settle();
    expect(player.log.length, before, reason: 'too short to count');
    await stopPlayback(tester, player);
  });

  testWidgets('World Tour: card with countdown, Next stop, End tour', (tester) async {
    final (state, player) = await pumpApp(tester);
    await tester.tap(find.byKey(const Key('start-tour')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('tour-card')), findsOneWidget);
    expect(find.textContaining('WORLD TOUR · STOP 1'), findsOneWidget);
    final first = state.place.city;
    await tester.tap(find.byKey(const Key('tour-next')));
    await tester.pump();
    await tester.pump();
    expect(state.place.city, isNot(first));
    expect(find.textContaining('WORLD TOUR · STOP 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tour-end')));
    await tester.pump();
    expect(state.tourActive, isFalse);
    expect(find.byKey(const Key('tour-card')), findsNothing);
    await stopPlayback(tester, player);
  });

  testWidgets('Discover: AIR banner opens All India Radio', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Discover'));
    await tester.pumpAndSettle();
    expect(find.text('Mood radio'), findsOneWidget);
    await tester.tap(find.byKey(const Key('air-banner')));
    await tester.pumpAndSettle();
    expect(find.text('All India Radio Bengaluru'), findsOneWidget);
    expect(find.text('Vividh Bharati'), findsOneWidget);
  });

  testWidgets('search "AIR" opens All India Radio', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('search-box')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search-field')), 'AIR');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Vividh Bharati'), findsOneWidget);
  });

  testWidgets('Library: passport, save a station, and switch theme in Appearance', (tester) async {
    final (state, _) = await pumpApp(tester);
    await tester.tap(find.byTooltip('Save').first);
    await tester.pump();
    expect(state.favorites, hasLength(1));
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('World Passport'), findsOneWidget);
    expect(find.text('Saved · 1'), findsOneWidget);
    await tester.tap(find.byKey(const Key('open-appearance')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('theme-daylight')));
    await tester.pumpAndSettle();
    expect(state.palette.id, 'daylight');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('Appearance: the theme gallery scrolls sideways and every theme can be picked', (tester) async {
    final (state, _) = await pumpApp(tester);
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-appearance')));
    await tester.pumpAndSettle();
    final gallery = find.byKey(const Key('theme-gallery'));
    expect(gallery, findsOneWidget);
    expect(tester.widget<ListView>(gallery).scrollDirection, Axis.horizontal);
    for (final id in ['onyx', 'mist', 'dial', 'graphite', 'midnight']) {
      // Swipe the row until the card can be tapped (left for later themes, right to come back).
      final card = find.byKey(Key('theme-$id'));
      for (var i = 0; i < 12 && card.hitTestable().evaluate().isEmpty; i++) {
        await tester.drag(gallery, Offset(id == 'midnight' ? 160 : -160, 0));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(Key('theme-$id')));
      await tester.pumpAndSettle();
      expect(state.palette.id, id);
    }
    expect(find.byKey(const Key('theme-aurora')), findsNothing);
    expect(find.byKey(const Key('theme-saffron')), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('Settings: widget transparency presets, glow and the live preview', (tester) async {
    final (state, _) = await pumpApp(tester);
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-appearance')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('widget-add')), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('widget-preview')), findsOneWidget);
    expect(state.widgetOpacity, 70);
    await tester.tap(find.byKey(const Key('widget-preset-0')));
    await tester.pumpAndSettle();
    expect(state.widgetOpacity, 0);
    expect(find.text('Fully clear'), findsOneWidget);
    await tester.tap(find.byKey(const Key('widget-preset-100')));
    await tester.pumpAndSettle();
    expect(state.widgetOpacity, 100);
    await tester.tap(find.byKey(const Key('widget-glow')));
    await tester.pumpAndSettle();
    expect(state.widgetGlow, isFalse);
    expect(state.store.getInt('skyband_widget_opacity'), 100);
  });

  testWidgets('Encrypted backup screen opens from the Library', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-backup-library')));
    await tester.pumpAndSettle();
    expect(find.text('Encrypted backup'), findsOneWidget);
    expect(find.text('Back up automatically'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('backup-last')), 200);
    expect(find.byKey(const Key('backup-create')), findsOneWidget);
    expect(find.byKey(const Key('backup-restore')), findsOneWidget);
    expect(find.text('No backup made from this phone yet'), findsOneWidget);
    // Choosing a too-short passphrase is caught before anything is encrypted.
    await tester.tap(find.byKey(const Key('backup-create')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pass-1')), 'short');
    await tester.enterText(find.byKey(const Key('pass-2')), 'short');
    await tester.tap(find.byKey(const Key('pass-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pass-error')), findsOneWidget);
  });

  testWidgets('Automatic backup: status, a change written a minute later, back up now, turn off', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final device = FakeDevice();
    var t = DateTime(2026, 12, 13, 21);
    final state = AppState(
      api: FakeApi(),
      player: FakePlayer(),
      store: await memoryStore(),
      device: device,
      backupCodec: const BackupCodec(iterations: 2000),
      clock: () => t,
    );
    await tester.pumpWidget(SkybandApp(state: state, showMap: false));
    await state.init();
    await tester.pumpAndSettle();
    await tester.runAsync(() => state.enableAutoBackup('correct horse'));
    // The follow-up check enableAutoBackup scheduled ran on the real clock; this swaps it for the test clock.
    expect(await state.runAutoBackup(), isFalse);
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-backup-library')));
    await tester.pumpAndSettle();
    expect(find.text('Back up automatically'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('auto-backup-switch'))).value, isTrue);
    expect(find.text('Updated just now'), findsOneWidget);

    // A change is written about a minute later (no sooner than 10 min after the last write).
    final before = device.writes;
    state.toggleFavorite(st('later'));
    await tester.pump(const Duration(seconds: 30));
    expect(device.writes, before);
    t = t.add(const Duration(minutes: 11));
    await tester.pump(const Duration(minutes: 10));
    await tester.pumpAndSettle();
    expect(device.writes, greaterThan(before));

    final w = device.writes;
    await tester.ensureVisible(find.byKey(const Key('auto-backup-now')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auto-backup-now')));
    await tester.pumpAndSettle();
    expect(state.autoBackupProblem, isNull);
    expect(device.writes, greaterThan(w));
    expect(find.text('Backup updated'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('auto-backup-switch')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('auto-backup-switch')));
    await tester.pumpAndSettle();
    expect(state.autoBackupOn, isFalse);
    expect(find.byKey(const Key('auto-backup-status')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('Featured (the star) lists its stations above a compact player bar while one plays', (tester) async {
    final (state, player) = await pumpApp(tester);
    await state.playFrom(featuredStations, featuredStations.first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Featured streams'));
    await tester.pumpAndSettle();
    expect(find.text('Featured'), findsWidgets);
    expect(find.text(featuredStations[2].name), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('mini-player'))).height, lessThan(100));
    await stopPlayback(tester, player);
  });

  testWidgets('the drawn globe and flat map animate a move without errors', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState(api: FakeApi(), player: FakePlayer(), store: await memoryStore(), clock: () => DateTime(2026, 12, 4, 21));
    await tester.pumpWidget(SkybandApp(state: state));
    await state.init();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('spin')));
    await tester.pumpAndSettle();
    expect(state.place.city, isNot('Bengaluru'));
    state.setMapView(MapView.flat);
    await tester.pumpAndSettle();
    await state.spin();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
