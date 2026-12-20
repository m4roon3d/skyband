import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/services/cast.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

void main() {
  late FakePlayer player;
  late FakeCaster caster;

  Future<AppState> make() async {
    player = FakePlayer();
    caster = FakeCaster();
    final s = AppState(api: FakeApi(), player: player, store: await memoryStore(), caster: caster, random: Random(1));
    await s.init();
    return s;
  }

  group('listen together', () {
    test('share links carry the stream', () async {
      final s = await make();
      final p = Uri.splitQueryString(Uri.parse(s.shareUrl(s.stations.first)).fragment);
      expect(p['s'], s.stations.first.url);
    });

    test('a friend’s link moves the map and plays their station, even one the directory doesn’t know', () async {
      final s = await make();
      await s.handleRemote('link:u=custom-abc&n=Persian%20Vibe&s=https%3A%2F%2Fpv.example%2Flive&la=35.7&lo=51.4&c=Tehran&co=Iran&cc=IR');
      await flush();
      expect(s.place.city, 'Tehran');
      expect(s.place.countryCode, 'IR');
      expect(s.current!.name, 'Persian Vibe');
      expect(s.current!.url, 'https://pv.example/live');
      expect(player.log, contains('load custom-abc'));
      expect(s.takeMessage(), 'Listening together: Persian Vibe');
    });

    test('a link to a station we already have uses ours', () async {
      final s = await make();
      final known = s.stations[1];
      await s.openSharedLink('#u=${known.id}&n=whatever');
      expect(s.current, known);
    });

    test('a link with nothing playable just says so', () async {
      final s = await make();
      await s.openSharedLink('u=gone-1&n=Gone');
      expect(s.current, isNot(predicate((x) => (x as dynamic)?.id == 'gone-1')));
      expect(s.takeMessage(), contains('isn’t available'));
    });
  });

  group('cast', () {
    test('connecting loads the station on the device and silences the phone; changes follow; stopping restores', () async {
      final s = await make();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      await flush();
      s.setCastDiscovery(true);
      caster.devicesCtl.add(const [CastDevice(id: 'lr', name: 'Living Room', description: 'Google TV')]);
      await flush();
      expect(s.castDevices.single.name, 'Living Room');
      await s.castTo(s.castDevices.single);
      expect(caster.log, contains('connect lr'));
      caster.statusCtl.add(const CastStatus(connected: true, device: 'Living Room', playing: true));
      await flush();
      expect(s.casting, isTrue);
      expect(player.volumes.last, 0);
      expect(caster.log.where((l) => l.startsWith('load ')).length, 1);
      await s.next();
      await flush();
      expect(caster.log.where((l) => l.startsWith('load ')).length, 2, reason: 'next station follows on the TV');
      player.status.add(PlayerStatus.paused);
      await flush();
      expect(caster.log.last, 'pause');
      caster.statusCtl.add(const CastStatus());
      await flush();
      expect(s.casting, isFalse);
      expect(player.volumes.last, 1);
    });

    test('content types for Cast receivers', () {
      expect(castContentType('AAC+', 'https://a/s'), 'audio/aac');
      expect(castContentType('', 'https://a/live.m3u8'), 'application/x-mpegURL');
      expect(castContentType('MP3', 'https://a/s'), 'audio/mpeg');
    });
  });
}
