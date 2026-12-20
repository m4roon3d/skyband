import 'dart:async';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:skyband/services/cast.dart';
import 'package:skyband/models/place.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/ambient.dart';
import 'package:skyband/services/device.dart';
import 'package:skyband/services/media_session.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/radio_api.dart';
import 'package:skyband/services/store.dart';

Station st(String id, {String name = '', String country = 'India', String cc = 'IN', String codec = 'MP3', int clicks = 100}) => Station(
      id: id,
      name: name.isEmpty ? 'Station $id' : name,
      url: 'https://stream.example.com/$id.mp3',
      country: country,
      countryCode: cc,
      codec: codec,
      bitrate: 128,
      clicks: clicks,
    );

class FakeApi implements RadioApi {
  List<Station> local = [st('a'), st('b'), st('c')];
  List<Station> air = [st('air1', name: 'All India Radio Bengaluru'), st('air2', name: 'Vividh Bharati')];
  bool down = false;
  int airCalls = 0;
  final scopes = <Scope>[];
  Place? reverse;

  @override
  Future<List<Station>> stationsFor(Place place, Scope scope) async {
    scopes.add(scope);
    if (down) throw StateError('offline');
    return local;
  }

  @override
  Future<List<Station>> search(String query) async {
    if (down) throw StateError('offline');
    return local.where((s) => s.name.toLowerCase().contains(query.toLowerCase())).toList();
  }

  @override
  Future<List<Station>> airStations() async {
    airCalls++;
    if (down) throw StateError('offline');
    return air;
  }

  @override
  Future<List<Station>> byTag(String tag) async => local;

  /// What "For you" searches return, and the searches it made.
  List<Station> directory = [];
  final searches = <Map<String, String>>[];
  @override
  Future<List<Station>> searchMany(List<Map<String, String>> queries) async {
    searches.addAll(queries);
    return directory;
  }

  @override
  Future<Place?> reverseGeocode(double lat, double lng) async => reverse;

  @override
  Future<Place?> geocode(String query) async =>
      query.toLowerCase() == 'mysuru' ? const Place(city: 'Mysuru', country: 'India', countryCode: 'IN', lat: 12.3, lng: 76.6) : null;
}

class FakePlayer implements RadioPlayer {
  // Asynchronous like just_audio's streams: events arrive on a later microtask, never re-entrantly.
  final status = StreamController<PlayerStatus>.broadcast();
  final index = StreamController<int?>.broadcast();
  final title = StreamController<String?>.broadcast();
  List<Station> queue = [];
  int i = 0;

  /// What the fake engine is "really" doing; tests set it to simulate audio playing despite a stale event.
  PlayerStatus engine = PlayerStatus.idle;

  @override
  PlayerStatus get currentStatus => engine;
  final log = <String>[];

  @override
  Stream<PlayerStatus> get statusStream => status.stream;
  @override
  Stream<int?> get indexStream => index.stream;
  @override
  Stream<String?> get titleStream => title.stream;

  @override
  Future<void> load(List<Station> q, int idx) async {
    queue = q;
    i = idx;
    log.add('load ${q[idx].id}');
  }

  @override
  Future<void> play() async {
    log.add('play');
    status.add(PlayerStatus.loading);
  }

  @override
  Future<void> pause() async {
    log.add('pause');
    status.add(PlayerStatus.paused);
  }

  @override
  Future<void> stop() async {
    log.add('stop');
    status.add(PlayerStatus.idle);
  }

  @override
  Future<void> next() async {
    log.add('next');
    if (i < queue.length - 1) {
      i++;
      index.add(i);
      status.add(PlayerStatus.loading);
    }
  }

  @override
  Future<void> previous() async {
    log.add('previous');
    if (i > 0) {
      i--;
      index.add(i);
    }
  }

  final volumes = <double>[];

  @override
  Future<void> setVolume(double v) async => volumes.add(v);

  RewindInfo? rewindInfo;
  bool rewindOn = true;
  final seeks = <Duration>[];

  @override
  RewindInfo? get rewind => rewindInfo;

  @override
  Future<void> seekBehindLive(Duration behind) async {
    seeks.add(behind);
    final r = rewindInfo;
    if (r != null) rewindInfo = RewindInfo(available: r.available, behind: behind);
  }

  @override
  set rewindEnabled(bool v) => rewindOn = v;

  RecentAudio? recent;
  @override
  RecentAudio? recentAudio(Duration length, {int maxBytes = 0, Duration minimum = Duration.zero}) => recent;

  @override
  Future<void> dispose() async {}
}

Future<Store> memoryStore([Map<String, Object> seed = const {}]) async {
  SharedPreferences.setMockInitialValues(seed);
  return Store.open();
}

/// Lets queued stream events reach their listeners.
Future<void> flush() => Future<void>.delayed(Duration.zero);

class FakeMixer implements AmbientMixer {
  final levels = <AmbientLayer, double>{};
  bool stopped = false;

  @override
  Future<void> setLevel(AmbientLayer layer, double volume) async => levels[layer] = volume;

  @override
  Future<void> stopAll() async => stopped = true;
}

class FakeDevice implements DeviceBridge {
  final commandsCtl = StreamController<String>.broadcast();
  final updates = <WidgetSnapshot>[];
  final saved = <String, Uint8List>{};
  Uint8List? toOpen;
  bool pinOk = true;
  bool notifications = false;
  bool grant = true;
  int asked = 0;
  int openedSettings = 0;

  @override
  Future<bool> notificationsEnabled() async => notifications;

  @override
  Future<bool> requestNotifications() async {
    asked++;
    if (grant) notifications = true;
    return notifications;
  }

  @override
  Future<void> openNotificationSettings() async => openedSettings++;

  @override
  Future<Map<String, String>> diagnose() async => {'Player notification': 'posted'};

  String shazam = 'opened';
  int shazamCalls = 0;
  @override
  Future<String> openShazam() async {
    shazamCalls++;
    return shazam;
  }

  @override
  Stream<String> get commands => commandsCtl.stream;

  @override
  Future<void> updateWidget(WidgetSnapshot s) async => updates.add(s);

  @override
  Future<bool> requestPinWidget() async => pinOk;

  @override
  Future<bool> hasWidget() async => updates.isNotEmpty;

  @override
  Future<bool> saveFile(String name, Uint8List bytes) async {
    saved[name] = bytes;
    return true;
  }

  @override
  Future<Uint8List?> openFile() async => toOpen;

  // ---- automatic backups: an in-memory folder and secret store
  ({String uri, String name})? folderToPick = (uri: 'content://tree/Documents', name: 'Documents');
  final folders = <String, Map<String, Uint8List>>{};
  final released = <String>[];
  final secrets = <String, String>{};
  bool folderReachable = true;
  int writes = 0;

  @override
  Future<({String uri, String name})?> pickBackupFolder() async {
    final f = folderToPick;
    if (f != null) folders.putIfAbsent(f.uri, () => {});
    return f;
  }

  @override
  Future<bool> folderAvailable(String folder) async => folderReachable && folders.containsKey(folder);

  @override
  Future<List<String>> listFolder(String folder) async => folders[folder]?.keys.toList() ?? const [];

  @override
  Future<void> writeToFolder(String folder, String name, Uint8List bytes) async {
    if (!folderReachable) throw Exception('gone');
    (folders[folder] ??= {})[name] = bytes;
    writes++;
  }

  @override
  Future<Uint8List?> readFromFolder(String folder, String name) async => folders[folder]?[name];

  @override
  Future<void> deleteFromFolder(String folder, String name) async => folders[folder]?.remove(name);

  @override
  Future<void> releaseFolder(String folder) async => released.add(folder);

  @override
  Future<String?> getSecret(String name) async => secrets[name];

  @override
  Future<void> putSecret(String name, String? value) async => value == null ? secrets.remove(name) : secrets[name] = value;
}

class FakeSession implements SessionSink {
  final published = <SessionInfo?>[];

  @override
  void publish(SessionInfo? info) => published.add(info);
}

class FakeCaster implements Caster {
  final devicesCtl = StreamController<List<CastDevice>>.broadcast();
  final statusCtl = StreamController<CastStatus>.broadcast();
  final errorsCtl = StreamController<String>.broadcast();
  final log = <String>[];

  @override
  Stream<List<CastDevice>> get devices => devicesCtl.stream;
  @override
  Stream<CastStatus> get status => statusCtl.stream;
  @override
  Stream<String> get errors => errorsCtl.stream;
  @override
  Future<void> discover(bool on) async => log.add('discover $on');
  @override
  Future<bool> connect(String id) async {
    log.add('connect $id');
    return true;
  }

  @override
  Future<bool> load({required String url, required String title, String subtitle = '', String? art, String contentType = 'audio/mpeg'}) async {
    log.add('load $url $contentType');
    return true;
  }

  @override
  Future<void> play() async => log.add('play');
  @override
  Future<void> pause() async => log.add('pause');
  @override
  Future<void> disconnect() async => log.add('disconnect');
}
