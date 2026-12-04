import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/catalogue.dart';
import '../models/place.dart';
import '../models/station.dart';
import '../services/player.dart';
import '../services/radio_api.dart';
import '../services/store.dart';

enum LoadStatus { idle, loading, ready, error }

enum BandFilter { all, fm, am, web }

typedef Locator = Future<({double lat, double lng})?> Function();

/// Everything the UI shows lives here. Plain ChangeNotifier, no extra state package.
class AppState extends ChangeNotifier {
  AppState({required this.api, required this.player, required this.store, this.locate, Random? random})
      : _random = random ?? Random() {
    _subs.add(player.statusStream.listen(_onStatus));
    _subs.add(player.indexStream.listen(_onIndex));
  }

  final RadioApi api;
  final RadioPlayer player;
  final Store store;
  final Locator? locate;
  final Random _random;
  final _subs = <StreamSubscription<Object?>>[];

  static const stallLimit = Duration(seconds: 12);
  static const webAppUrl = 'https://m4roon3d.github.io/skyband/';

  // Bottom navigation: 0 Explore, 1 Featured, 2 AIR, 3 Library
  int tab = 0;

  void setTab(int i) {
    tab = i;
    if (i == 2) unawaited(loadAir());
    notifyListeners();
  }

  // Place + scope
  Place place = anchorPlaces.first;
  Scope scope = Scope.nearby;
  BandFilter band = BandFilter.all;

  // Lists
  List<Station> stations = const [];
  LoadStatus stationsStatus = LoadStatus.idle;
  List<Station> air = const [];
  LoadStatus airStatus = LoadStatus.idle;
  List<Station> searchResults = const [];
  LoadStatus searchStatus = LoadStatus.idle;
  String searchQuery = '';
  List<Station> favorites = const [];
  List<Station> recent = const [];
  List<Station> get featured => featuredStations;

  // Player
  Station? current;
  List<Station> queue = const [];
  PlayerStatus status = PlayerStatus.idle;
  final Set<String> failed = {};
  bool autoSkip = true;
  DateTime? sleepAt;
  String? message; // one-shot toast text, cleared by the UI
  Timer? _stallTimer;
  Timer? _sleepTimer;
  int _loadSeq = 0;
  bool _disposed = false;

  bool get isPlaying => status == PlayerStatus.playing;
  bool get isBusy => status == PlayerStatus.loading;

  Future<void> init() async {
    favorites = store.favorites;
    recent = store.recent;
    autoSkip = store.autoSkip;
    place = store.lastPlace ?? anchorPlaces.first;
    scope = store.lastScope;
    current = store.lastStation; // shown in the mini player, never autoplayed
    notifyListeners();
    await loadStations();
  }

  List<Station> filtered(List<Station> list) {
    final out = band == BandFilter.all
        ? [...list]
        : list.where((s) => s.band.name == band.name).toList();
    out.sort((a, b) {
      final fa = failed.contains(a.id) ? 1 : 0, fb = failed.contains(b.id) ? 1 : 0;
      if (fa != fb) return fa - fb;
      return b.reliability - a.reliability != 0 ? b.reliability - a.reliability : b.clicks - a.clicks;
    });
    return out;
  }

  void setBand(BandFilter b) {
    band = b;
    notifyListeners();
  }

  Future<void> loadStations() async {
    final seq = ++_loadSeq;
    stationsStatus = LoadStatus.loading;
    notifyListeners();
    try {
      final res = await api.stationsFor(place, scope);
      if (seq != _loadSeq || _disposed) return;
      stations = res;
      stationsStatus = LoadStatus.ready;
    } catch (_) {
      if (seq != _loadSeq || _disposed) return;
      stations = featuredStations; // the dial never goes silent: fall back to the free official streams
      stationsStatus = LoadStatus.error;
    }
    notifyListeners();
  }

  Future<void> setScope(Scope s) async {
    if (s == scope && stationsStatus != LoadStatus.error) return;
    scope = s;
    unawaited(store.setLastScope(s));
    await loadStations();
  }

  Future<void> setPlace(Place p, {Scope? withScope}) async {
    place = p;
    if (withScope != null) scope = withScope;
    unawaited(store.setLastPlace(p));
    unawaited(store.setLastScope(scope));
    await loadStations();
  }

  /// Tapping the map: tune to that spot, named by reverse geocoding when possible.
  Future<void> tuneTo(double lat, double lng) async {
    final named = await api.reverseGeocode(lat, lng);
    await setPlace(named ?? Place(city: 'Dropped pin', lat: lat, lng: lng), withScope: Scope.nearby);
  }

  Future<bool> useMyLocation() async {
    final l = locate;
    if (l == null) return false;
    final pos = await l();
    if (pos == null) {
      _toast('Location unavailable. Tap the map to pick a place instead.');
      return false;
    }
    await tuneTo(pos.lat, pos.lng);
    return true;
  }

  Future<void> spin() async {
    final pool = anchorPlaces.where((p) => p.city != place.city).toList();
    final p = pool[_random.nextInt(pool.length)];
    _toast('Spun to ${p.city}');
    await setPlace(p, withScope: Scope.nearby);
  }

  Future<void> loadAir({bool force = false}) async {
    if (airStatus == LoadStatus.loading) return;
    if (airStatus == LoadStatus.ready && !force) return;
    airStatus = LoadStatus.loading;
    notifyListeners();
    try {
      air = await api.airStations();
      airStatus = LoadStatus.ready;
    } catch (_) {
      airStatus = LoadStatus.error;
    }
    if (!_disposed) notifyListeners();
  }

  static final _airShortcut = RegExp(r'^(air|a{1,2}kashvani|all\s*india\s*radio|vividh\s*bharati|prasar\s*bharati)$', caseSensitive: false);
  static bool isAirShortcut(String q) => _airShortcut.hasMatch(q.trim());

  /// Station search. A place name moves the map; otherwise names and tags worldwide.
  Future<void> search(String q) async {
    searchQuery = q.trim();
    if (searchQuery.isEmpty) {
      searchResults = const [];
      searchStatus = LoadStatus.idle;
      notifyListeners();
      return;
    }
    searchStatus = LoadStatus.loading;
    notifyListeners();
    try {
      searchResults = await api.search(searchQuery);
      searchStatus = LoadStatus.ready;
    } catch (_) {
      searchResults = const [];
      searchStatus = LoadStatus.error;
    }
    if (!_disposed) notifyListeners();
  }

  /// Flies to a typed place. Returns false when the text isn't a place.
  Future<bool> goToPlace(String q) async {
    final hit = await api.geocode(q.trim());
    if (hit == null) return false;
    _toast('Tuned: ${hit.city}${hit.country.isEmpty ? '' : ', ${hit.country}'}');
    await setPlace(hit, withScope: Scope.nearby);
    return true;
  }

  // --- Playback ---

  /// Plays [s] with [list] as the next/previous queue (so lock-screen skip stays in the same list).
  Future<void> playFrom(List<Station> list, Station s) async {
    final base = list.contains(s) ? list : [s, ...list];
    final i = base.indexOf(s);
    final start = max(0, i - 40);
    queue = base.sublist(start, min(base.length, start + 100));
    current = s;
    status = PlayerStatus.loading;
    _remember(s);
    notifyListeners();
    await player.load(queue, queue.indexOf(s));
    await player.play();
  }

  Future<void> togglePlay() async {
    final c = current;
    if (c == null) return;
    if (isPlaying || isBusy) {
      await player.pause();
    } else if (queue.isEmpty || !queue.contains(c)) {
      await playFrom([c], c);
    } else {
      await player.play();
    }
  }

  Future<void> next() => player.next();
  Future<void> previous() => player.previous();

  void _onIndex(int? i) {
    if (i == null || i < 0 || i >= queue.length) return;
    final s = queue[i];
    if (s == current) return;
    current = s;
    _remember(s);
    notifyListeners();
  }

  void _onStatus(PlayerStatus s) {
    status = s;
    _stallTimer?.cancel();
    final c = current;
    if (s == PlayerStatus.loading && c != null) {
      _stallTimer = Timer(stallLimit, () => _fail(c, 'not responding'));
    } else if (s == PlayerStatus.error && c != null) {
      _fail(c, 'offline');
    } else if (s == PlayerStatus.playing && c != null) {
      failed.remove(c.id);
    }
    if (!_disposed) notifyListeners();
  }

  void _fail(Station s, String why) {
    if (current != s) return;
    failed.add(s.id);
    final i = queue.indexOf(s);
    final canSkip = autoSkip && i >= 0 && i < queue.length - 1;
    _toast(canSkip ? '${s.name} is $why, skipping' : '${s.name} is $why');
    if (canSkip) {
      unawaited(player.next());
    } else {
      status = PlayerStatus.error;
      unawaited(player.stop());
    }
    if (!_disposed) notifyListeners();
  }

  void _remember(Station s) {
    recent = [s, ...recent.where((r) => r != s)].take(50).toList();
    unawaited(store.setRecent(recent));
    unawaited(store.setLastStation(s));
  }

  bool isFavorite(Station s) => favorites.contains(s);

  void toggleFavorite(Station s) {
    final was = isFavorite(s);
    favorites = was ? favorites.where((f) => f != s).toList() : [s, ...favorites];
    unawaited(store.setFavorites(favorites));
    _toast(was ? 'Removed "${s.name}"' : 'Saved "${s.name}"');
    notifyListeners();
  }

  void setAutoSkip(bool v) {
    autoSkip = v;
    unawaited(store.setAutoSkip(v));
    notifyListeners();
  }

  void setSleepTimer(Duration? d) {
    _sleepTimer?.cancel();
    if (d == null) {
      sleepAt = null;
      _toast('Sleep timer off');
    } else {
      sleepAt = DateTime.now().add(d);
      _sleepTimer = Timer(d, () {
        sleepAt = null;
        unawaited(player.pause());
        _toast('Sleep timer: paused');
        if (!_disposed) notifyListeners();
      });
      _toast('Sleeping in ${d.inMinutes} min');
    }
    notifyListeners();
  }

  void clearRecent() {
    recent = const [];
    unawaited(store.setRecent(recent));
    notifyListeners();
  }

  /// Link that opens the same station and place in the web app.
  String shareUrl([Station? s]) {
    final st = s ?? current;
    final p = <String, String>{};
    if (st != null) {
      p['u'] = st.id;
      p['n'] = st.name.length > 80 ? st.name.substring(0, 80) : st.name;
    }
    p['la'] = place.lat.toStringAsFixed(3);
    p['lo'] = place.lng.toStringAsFixed(3);
    if (place.city.isNotEmpty) p['c'] = place.city;
    if (place.country.isNotEmpty) p['co'] = place.country;
    if (place.countryCode.length == 2) p['cc'] = place.countryCode;
    return '$webAppUrl#${Uri(queryParameters: p).query}';
  }

  void _toast(String m) => message = m;

  String? takeMessage() {
    final m = message;
    message = null;
    return m;
  }

  @override
  void dispose() {
    _disposed = true;
    _stallTimer?.cancel();
    _sleepTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
