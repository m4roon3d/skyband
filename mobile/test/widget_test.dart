import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skyband/app.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

void main() {
  Future<(AppState, FakePlayer)> pumpApp(WidgetTester tester) async {
    final player = FakePlayer();
    final state = AppState(api: FakeApi(), player: player, store: await memoryStore());
    await tester.pumpWidget(SkybandApp(state: state, showMap: false));
    await state.init();
    await tester.pumpAndSettle();
    return (state, player);
  }

  testWidgets('shows the lowercase brand, scopes and local stations', (tester) async {
    await pumpApp(tester);
    expect(find.text('skyband'), findsOneWidget);
    for (final s in ['Nearby', 'State', 'Country', 'World']) {
      expect(find.text(s), findsOneWidget);
    }
    expect(find.text('Station a'), findsOneWidget);
    expect(find.byKey(const Key('mini-player')), findsNothing);
  });

  testWidgets('tapping a station shows the mini player', (tester) async {
    final (state, player) = await pumpApp(tester);
    await tester.tap(find.text('Station b'));
    await tester.pump();
    expect(find.byKey(const Key('mini-player')), findsOneWidget);
    expect(player.log, ['load b', 'play']);
    expect(state.current!.id, 'b');
    player.status.add(PlayerStatus.playing); // clears the stall guard timer
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);
  });

  testWidgets('AIR tab loads All India Radio', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('AIR'));
    await tester.pumpAndSettle();
    expect(find.text('All India Radio'), findsOneWidget);
    expect(find.text('All India Radio Bengaluru'), findsOneWidget);
    expect(find.text('Vividh Bharati'), findsOneWidget);
  });

  testWidgets('Featured tab lists the free official streams', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Featured').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('SomaFM'), findsWidgets);
  });

  testWidgets('search "AIR" jumps to the AIR tab', (tester) async {
    final (state, _) = await pumpApp(tester);
    await tester.tap(find.byKey(const Key('search-box')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search-field')), 'AIR');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(state.tab, 2);
    expect(find.text('Vividh Bharati'), findsOneWidget);
  });

  testWidgets('saving from a tile puts it in Library', (tester) async {
    final (state, _) = await pumpApp(tester);
    await tester.tap(find.byTooltip('Save').first);
    await tester.pump();
    expect(state.favorites, hasLength(1));
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('Station a'), findsWidgets);
    await tester.pump(const Duration(seconds: 5)); // let the toast expire
    await tester.pumpAndSettle();
  });
}
