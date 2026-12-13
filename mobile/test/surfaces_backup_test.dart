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
        'skyband_theme': 'onyx',
        'skyband_shading': false,
        'skyband_widget_opacity': 25,
        'skyband_alarm': 123,
        'skyband_last_backup': 456,
        'someone_else': 'x',
      });
      final d = store.dump();
      expect(d.keys, ['skyband_shading', 'skyband_theme', 'skyband_widget_opacity']);
      expect(Store.untyped(d['skyband_theme']), 'onyx');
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
      a.setTheme('onyx');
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
      expect(b.themeId, 'onyx');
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

  group('automatic backup', () {
    Future<(AppState, FakeDevice, DateTime Function(), void Function(DateTime))> make() async {
      var t = DateTime(2026, 12, 13, 21);
      final device = FakeDevice();
      final a = AppState(api: FakeApi(), player: FakePlayer(), store: await memoryStore(), device: device, backupCodec: codec, clock: () => t);
      await a.init();
      return (a, device, () => t, (DateTime v) => t = v);
    }

    const folder = 'content://tree/Documents';

    test('turning it on writes the backup and a dated copy that open with the passphrase', () async {
      final (a, device, _, _) = await make();
      a.toggleFavorite(st('fav1'));
      expect(await a.enableAutoBackup('correct horse'), isTrue);
      expect(a.autoBackupOn, isTrue);
      expect(a.autoBackupFolderName, 'Documents');
      expect(a.autoBackupProblem, isNull);
      expect(a.autoBackupAt, DateTime(2026, 12, 13, 21));
      expect(a.lastBackup, DateTime(2026, 12, 13, 21));
      final files = device.folders[folder]!;
      expect(files.keys, containsAll(['skyband-backup.skyband', 'skyband-auto-2026-12-13.skyband']));
      final back = await codec.decrypt(files['skyband-backup.skyband']!, 'correct horse');
      final prefs = back['prefs']! as Map<String, Object?>;
      expect(Store.parseStations(Store.untyped(prefs['skyband_favorites'])).map((s) => s.id), ['fav1']);
      expect(prefs.keys.where((k) => k.startsWith('skyband_auto_backup')), isEmpty, reason: 'folder settings stay on this phone');
      // Only the stretched key is kept, never the passphrase.
      expect(device.secrets.values.single, isNot(contains('correct horse')));
      a.dispose();
    });

    test('writes only when something changed, or once a new day starts', () async {
      final (a, device, now, setNow) = await make();
      await a.enableAutoBackup('correct horse');
      final w = device.writes;
      expect(await a.runAutoBackup(), isFalse, reason: 'nothing changed');
      expect(device.writes, w);
      a.toggleFavorite(st('fav9'));
      expect(await a.runAutoBackup(), isTrue);
      setNow(now().add(const Duration(days: 1)));
      expect(await a.runAutoBackup(), isTrue, reason: 'a new day writes the daily copy');
      expect(device.folders[folder]!.keys, contains('skyband-auto-2026-12-14.skyband'));
      a.dispose();
    });

    test('keeps the newest 3 daily copies and leaves other files alone', () async {
      final (a, device, now, setNow) = await make();
      await a.enableAutoBackup('correct horse');
      device.folders[folder]!['skyband-backup-2026-12-01.skyband'] = Uint8List(1); // a manual backup
      device.folders[folder]!['notes.txt'] = Uint8List(1);
      for (var i = 0; i < 5; i++) {
        setNow(now().add(const Duration(days: 1)));
        await a.runAutoBackup();
      }
      final dated = device.folders[folder]!.keys.where((k) => k.startsWith('skyband-auto-')).toList()..sort();
      expect(dated, ['skyband-auto-2026-12-16.skyband', 'skyband-auto-2026-12-17.skyband', 'skyband-auto-2026-12-18.skyband']);
      expect(device.folders[folder]!.keys, containsAll(['skyband-backup.skyband', 'skyband-backup-2026-12-01.skyband', 'notes.txt']));
      a.dispose();
    });

    test('a folder that went away is reported, and the next good backup clears it', () async {
      final (a, device, _, _) = await make();
      await a.enableAutoBackup('correct horse');
      device.folderReachable = false;
      expect(await a.runAutoBackup(force: true), isFalse);
      expect(a.autoBackupProblem, contains('Pick the folder again'));
      device.folderReachable = true;
      expect(await a.runAutoBackup(), isTrue, reason: 'a pending problem retries even with no changes');
      expect(a.autoBackupProblem, isNull);
      a.dispose();
    });

    test('a missing key asks for the passphrase again', () async {
      final (a, device, _, _) = await make();
      await a.enableAutoBackup('correct horse');
      device.secrets.clear(); // e.g. settings restored by Android onto a new phone
      expect(await a.runAutoBackup(force: true), isFalse);
      expect(a.autoBackupProblem, contains('passphrase again'));
      a.dispose();
    });

    test('cancelling the folder picker leaves it off; turning it off keeps the files', () async {
      final (a, device, _, _) = await make();
      device.folderToPick = null;
      expect(await a.enableAutoBackup('correct horse'), isFalse);
      expect(a.autoBackupOn, isFalse);
      device.folderToPick = (uri: folder, name: 'Documents');
      await a.enableAutoBackup('correct horse');
      await a.disableAutoBackup();
      expect(a.autoBackupOn, isFalse);
      expect(a.autoBackupAt, isNull);
      expect(device.secrets, isEmpty);
      expect(device.released, [folder]);
      expect(device.folders[folder]!.keys, contains('skyband-backup.skyband'));
      a.dispose();
    });

    test('changing the folder moves backups there and lets go of the old one', () async {
      final (a, device, _, _) = await make();
      await a.enableAutoBackup('correct horse');
      device.folderToPick = (uri: 'content://tree/Sync', name: 'Sync');
      expect(await a.changeAutoBackupFolder(), isTrue);
      expect(a.autoBackupFolderName, 'Sync');
      expect(device.released, [folder]);
      expect(device.folders['content://tree/Sync']!.keys, contains('skyband-backup.skyband'));
      a.dispose();
    });

    test('a restore never brings in another phone\'s backup folder', () async {
      final (a, _, _, _) = await make();
      await a.restoreBackup({
        'format': 'skyband-backup',
        'prefs': {
          'skyband_auto_backup_folder': {'t': 's', 'v': 'content://elsewhere'},
          'skyband_theme': {'t': 's', 'v': 'dial'},
        },
      });
      expect(a.autoBackupOn, isFalse);
      expect(a.themeId, 'dial');
      a.dispose();
    });
  });
}
