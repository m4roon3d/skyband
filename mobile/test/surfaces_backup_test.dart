import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/services/art.dart';
import 'package:skyband/services/backup.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/store.dart';
import 'package:skyband/services/surfaces.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const codec = BackupCodec(iterations: 2000); // fast for tests; the app uses 310 000

  group('BackupCodec', () {
    test('round-trips a payload and never stores it in the clear', () async {
      final bytes = await codec.encrypt({'hello': 'skyband', 'n': 3}, 'correct horse');
      final text = utf8.decode(bytes);
      expect(text, isNot(contains('hello')), reason: 'payload must be encrypted');
      final f = jsonDecode(text) as Map<String, Object?>;
      expect(f['skyband'], 'encrypted-backup');
      expect(f['cipher'], 'AES-256-GCM');
      expect(f['kdf'], 'PBKDF2-HMAC-SHA256');
      expect(await codec.decrypt(bytes, 'correct horse'), {'hello': 'skyband', 'n': 3});
    });

    test('two backups of the same data differ (fresh salt and nonce)', () async {
      final a = await codec.encrypt({'x': 1}, 'passphrase1');
      final b = await codec.encrypt({'x': 1}, 'passphrase1');
      expect(utf8.decode(a), isNot(utf8.decode(b)));
    });

    test('wrong passphrase, tampering, junk and short passphrases are refused', () async {
      final bytes = await codec.encrypt({'x': 1}, 'passphrase1');
      await expectLater(codec.decrypt(bytes, 'passphrase2'), throwsA(isA<BackupException>()));

      final f = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      final ct = base64Decode(f['ct']! as String);
      ct[0] ^= 1;
      f['ct'] = base64Encode(ct);
      final tampered = Uint8List.fromList(utf8.encode(jsonEncode(f)));
      await expectLater(codec.decrypt(tampered, 'passphrase1'), throwsA(isA<BackupException>()));

      await expectLater(codec.decrypt(Uint8List.fromList(utf8.encode('not json')), 'x'), throwsA(isA<BackupException>()));
      await expectLater(codec.decrypt(Uint8List.fromList(utf8.encode('{"skyband":"nope"}')), 'x'), throwsA(isA<BackupException>()));
      await expectLater(codec.encrypt({'x': 1}, 'short'), throwsA(isA<BackupException>()));
    });
  });

  group('Store backup format', () {
    test('dump keeps typed skyband keys and leaves out device-only ones', () async {
      final store = await memoryStore({
        'skyband_theme': 'aurora',
        'skyband_shading': false,
        'skyband_widget_opacity': 25,
        'skyband_alarm': 123,
        'skyband_last_backup': 456,
        'someone_else': 'x',
      });
      final d = store.dump();
      expect(d.keys, ['skyband_shading', 'skyband_theme', 'skyband_widget_opacity']);
      expect(Store.untyped(d['skyband_theme']), 'aurora');
      expect(Store.untyped(d['skyband_shading']), false);
      expect(Store.untyped(d['skyband_widget_opacity']), 25);
      expect(Store.untyped({'t': 'i', 'v': 'nope'}), isNull);
    });
  });

  group('AppState backup', () {
    test('restore merges saved stations and stamps, replaces settings, skips the alarm', () async {
      final a = AppState(api: FakeApi(), player: FakePlayer(), store: await memoryStore());
      await a.init();
      a.toggleFavorite(st('fav1'));
      a.toggleFavorite(st('fav2'));
      a.setTheme('aurora');
      a.setWidgetOpacity(25);
      a.setWidgetGlow(false);
      a.setAlarm(7, 0);
      await a.playFrom([st('jp', country: 'Japan', cc: 'JP')], st('jp', country: 'Japan', cc: 'JP'));
      (a.player as FakePlayer).status.add(PlayerStatus.playing);
      await flush();
      expect(a.passport.map((p) => p.country), contains('Japan'));
      final file = await codec.encrypt(a.buildBackup(), 'my passphrase');
      a.dispose();

      // A second phone with one saved station of its own.
      final b = AppState(api: FakeApi(), player: FakePlayer(), store: await memoryStore());
      await b.init();
      b.toggleFavorite(st('mine'));
      final data = await codec.decrypt(file, 'my passphrase');
      final preview = b.previewBackup(data);
      expect(preview.saved, 2);
      expect(preview.stamps, 1);

      final r = await b.restoreBackup(data);
      expect(r.savedAdded, 2);
      expect(r.stampsAdded, 1);
      expect(b.favorites.map((s) => s.id), ['mine', 'fav2', 'fav1']);
      expect(b.themeId, 'aurora');
      expect(b.widgetOpacity, 25);
      expect(b.widgetGlow, isFalse);
      expect(b.passport.single.country, 'Japan');
      expect(b.alarmAt, isNull, reason: 'alarms belong to the phone they were set on');

      // Restoring the same file again adds nothing.
      final again = await b.restoreBackup(data);
      expect(again.savedAdded, 0);
      expect(again.stampsAdded, 0);
      b.dispose();
    });

    test('a decrypted file that is not a skyband backup is rejected', () async {
      final s = AppState(api: FakeApi(), player: FakePlayer(), store: await memoryStore());
      await s.init();
      expect(() => s.previewBackup({'format': 'other'}), throwsFormatException);
      s.dispose();
    });
  });

  group('remote controls', () {
    test('lock screen and widget commands drive the same player as the app', () async {
      final player = FakePlayer();
      final device = FakeDevice();
      final s = AppState(api: FakeApi(), player: player, store: await memoryStore(), device: device);
      await s.init();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      await flush();

      device.commandsCtl.add('favorite');
      await flush();
      expect(s.isFavorite(s.stations.first), isTrue);

      await s.handleRemote('pause');
      expect(player.log.last, 'pause');
      await flush();
      await s.handleRemote('play');
      expect(player.log.last, 'play');
      await s.handleRemote('next');
      expect(player.log.last, 'next');
      await s.handleRemote('stop');
      expect(player.log.last, 'stop');
      s.dispose();
    });
  });

  group('lock-screen controls', () {
    test('first playback asks for notifications once; Settings can fix it later', () async {
      final player = FakePlayer();
      final device = FakeDevice()..grant = false;
      final s = AppState(api: FakeApi(), player: player, store: await memoryStore(), device: device);
      await s.init();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      await flush();
      await flush();
      expect(device.asked, 1);
      expect(s.lockScreenControls, isFalse);

      // Playing again (even after a restart) doesn't nag.
      player.status.add(PlayerStatus.paused);
      player.status.add(PlayerStatus.playing);
      await flush();
      expect(device.asked, 1);
      final again = AppState(api: FakeApi(), player: FakePlayer(), store: s.store, device: device);
      await again.ensureLockScreenControls();
      expect(device.asked, 1);
      again.dispose();

      // The Settings button: Android refuses to ask again, so the system page opens.
      await s.fixLockScreenControls();
      expect(device.openedSettings, 1);
      device.notifications = true; // the user switched them on there
      await s.refreshLockScreenControls();
      expect(s.lockScreenControls, isTrue);
      s.dispose();
    });

    test('the Check report combines skyband, the session and Android', () async {
      final s = AppState(api: FakeApi(), player: FakePlayer(), store: await memoryStore(), device: FakeDevice());
      await s.init();
      s.sessionReport = () => {'Session': 'playing true'};
      final r = await s.lockScreenReport();
      expect(r['skyband status'], 'idle');
      expect(r['Session'], 'playing true');
      expect(r['Player notification'], 'posted');
      s.dispose();
    });

    test('nothing is asked when notifications are already on', () async {
      final player = FakePlayer();
      final device = FakeDevice()..notifications = true;
      final s = AppState(api: FakeApi(), player: player, store: await memoryStore(), device: device);
      await s.init();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      await flush();
      await flush();
      expect(device.asked, 0);
      expect(s.lockScreenControls, isTrue);
      s.dispose();
    });
  });

  group('SurfaceSync', () {
    test('lock screen and widget follow the station, status, favourite and widget style', () async {
      final player = FakePlayer();
      final device = FakeDevice();
      final session = FakeSession();
      final s = AppState(api: FakeApi(), player: player, store: await memoryStore());
      await s.init();
      final sync = SurfaceSync(app: s, session: session, device: device)..start();
      await flush();
      expect(session.published.last, isNull, reason: 'nothing tuned yet');
      expect(device.updates.last.status, 'idle');
      expect(device.updates.last.hasStation, isFalse);

      await s.playFrom(s.stations, s.stations[1]);
      player.status.add(PlayerStatus.playing);
      await flush();
      await flush();
      final info = session.published.last!;
      expect(info.title, 'Station b');
      expect(info.status, PlayerStatus.playing);
      expect(device.updates.last.status, 'playing');
      expect(device.updates.last.title, 'Station b');
      expect(device.updates.last.initials, 'SB');

      final before = device.updates.length;
      s.recordListening(10); // notifies, but nothing on the widget changed
      await flush();
      expect(device.updates.length, before);

      s.toggleFavorite(s.stations[1]);
      await flush();
      expect(session.published.last!.favorite, isTrue);
      expect(device.updates.last.favorite, isTrue);

      s.setWidgetOpacity(10);
      await flush();
      expect(device.updates.last.opacity, 10);
      expect(device.updates.last.colors['text'], 0xFFFFFFFF, reason: 'clear widgets use light text on the wallpaper');
      s.setWidgetOpacity(80);
      await flush();
      expect(device.updates.last.colors['text'], s.palette.text.toARGB32());

      s.nowPlayingText = 'Artist – Song';
      s.setShading(false); // any change notifies
      await flush();
      expect(session.published.last!.title, 'Artist – Song');
      expect(session.published.last!.artist, 'Station b');
      sync.stop();
      s.dispose();
    });
  });

  test('station initials', () {
    expect(stationInitials('Radio Paradise'), 'RP');
    expect(stationInitials('KEXP 90.3'), 'KE');
    expect(stationInitials('jazz'), 'J');
    expect(stationInitials('The Groove Salad'), 'GS');
    expect(stationInitials('104.8 FM'), 'FM');
    expect(stationInitials('FM Gold'), 'FG');
    expect(stationInitials('...'), '♪');
  });
}
