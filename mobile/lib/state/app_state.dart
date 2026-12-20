import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/catalogue.dart';
import '../geo/astro.dart';
import '../geo/projection.dart';
import '../models/place.dart';
import '../models/station.dart';
import '../services/agent.dart';
import '../services/ai_listen.dart';
import '../services/song_ai.dart';
import '../services/album_art.dart';
import '../services/backup.dart';
import '../services/ambient.dart';
import '../services/cast.dart';
import '../services/device.dart';
import '../services/dj.dart';
import '../services/media_session.dart';
import '../services/error_log.dart';
import '../services/recommend.dart';
import '../services/song.dart';
import '../services/station_probe.dart';
import '../services/stream_format.dart';
import '../services/taste.dart';
import '../services/now_playing.dart';
import '../services/player.dart';
import '../services/radio_api.dart';
import '../services/store.dart';
import '../ui/theme.dart';

enum LoadStatus { idle, loading, ready, error }

enum BandFilter { all, fm, am, web }

enum SortMode { smart, likely, popular, hifi, closest }

enum MapView { globe, flat, street, satellite }

extension SortLabel on SortMode {
  String get label => switch (this) {
        SortMode.smart => 'Smart',
        SortMode.likely => 'Most likely',
        SortMode.popular => 'Popular',
        SortMode.hifi => 'Hi-Fi',
        SortMode.closest => 'Closest',
      };
}

extension MapViewLabel on MapView {
  String get label => switch (this) {
        MapView.globe => 'Globe',
        MapView.flat => 'Flat',
        MapView.street => 'Street',
        MapView.satellite => 'Satellite',
      };
}

typedef Locator = Future<({double lat, double lng})?> Function();

/// Why "Near me" couldn't get a location, in words for the user (thrown by a [Locator]).
class LocationIssue implements Exception {
  const LocationIssue(this.message);
  final String message;
  @override
  String toString() => message;
}

class PassportStamp {
  const PassportStamp(this.country, this.countryCode);
  final String country;
  final String countryCode;
  Map<String, String> toJson() => {'country': country, 'countryCode': countryCode};
}

/// What a restore brought in, for the confirmation message.
class RestoreSummary {
  const RestoreSummary({required this.savedAdded, required this.stampsAdded, required this.settings});
  final int savedAdded;
  final int stampsAdded;
  final int settings;
}

/// What's inside a decrypted backup, before restoring it.
class BackupPreview {
  const BackupPreview({required this.saved, required this.stamps, required this.created, required this.listenedSeconds});
  final int saved;
  final int stamps;
  final DateTime? created;
  final int listenedSeconds;
}

class StationStat {
  const StationStat(this.name, this.seconds);
  final String name;
  final int seconds;
}

/// Everything the UI shows lives here. Plain ChangeNotifier, no extra state package.
class AppState extends ChangeNotifier implements CarLibrary {
  AppState({
    required this.api,
    required this.player,
    required this.store,
    this.locate,
    this.ambient,
    this.device,
    this.sampler,
    this.formatProbe,
    this.artClient,
    this.linkClient,
    this.deezerClient,
    this.caster,
    this.djVoice,
    SongRecognizer? recognizer,
    AiModel? ai,
    NowPlayingClient? nowPlaying,
    Random? random,
    DateTime Function()? clock,
    this.backupCodec = const BackupCodec(),
  })  : _random = random ?? Random(),
        _now = clock ?? DateTime.now,
        _nowPlaying = nowPlaying,
        _builtInRecognizer = recognizer,
        _aiOverride = ai {
    _subs.add(player.statusStream.listen(_onStatus));
    _subs.add(player.titleStream.listen(_onStreamTitle));
    _subs.add(player.indexStream.listen(_onIndex));
    final d = device;
    if (d != null) _subs.add(d.commands.listen((c) => unawaited(handleRemote(c))));
    final k = caster;
    if (k != null) {
      _subs.add(k.devices.listen((list) {
        castDevices = list;
        notifyListeners();
      }));
      _subs.add(k.status.listen(_onCastStatus));
      _subs.add(k.errors.listen((e) {
        _toast(e);
        notifyListeners();
      }));
      addListener(_castSync);
    }
  }

  final RadioApi api;
  final RadioPlayer player;

  /// Encrypts backups (fewer PBKDF2 rounds in tests).
  final BackupCodec backupCodec;
  final Store store;
  final Locator? locate;
  final AmbientMixer? ambient;

  /// Home-screen widget and system file picker (Android only; null in tests and elsewhere).
  final DeviceBridge? device;
  final NowPlayingClient? _nowPlaying;

  /// Records a sample of the stream for song recognition (null in tests that don't need it).
  final StreamSampler? sampler;

  /// Album covers for the song on the air (iTunes Search).
  final AlbumArtClient? artClient;

  /// The cover of the song on the air, when one was found.
  Uri? albumArt;
  int _artSeq = 0;

  /// Exact links to the song on Spotify, YouTube Music, YouTube and Apple Music (song.link).
  final SongLinkClient? linkClient;

  /// Deezer's catalogue, checked when Apple's has no match (null in tests that don't need it).
  final DeezerClient? deezerClient;

  /// AI clean-ups of station title text, so each song costs at most one call.
  final Map<String, SongGuess?> _titleFixes = {};

  /// Finds the song on the catalogues for its cover and exact links: Apple first, then Deezer, then (with
  /// an AI key) the AI's spelling of it. A song nobody carries is marked so, instead of offering dead searches.
  Future<void> _findArt(Song s, {SongGuess? guess}) async {
    final c = artClient;
    final seq = ++_artSeq;
    if (c == null) return;
    bool stale() => seq != _artSeq || _disposed || song != s;
    var match = await c.lookup(s);
    if (stale()) return;
    if (match?.cover != albumArt) {
      albumArt = match?.cover;
      notifyListeners();
    }
    final d = deezerClient;
    var g = guess;
    var looked = false; // looked on more than Apple, with real names
    if (match == null && d != null && s.artist.isNotEmpty) {
      match = await d.lookup(s);
      looked = true;
      if (stale()) return;
    }
    if (match == null && s.title.isNotEmpty) {
      final m = textModel;
      final key = s.display.toLowerCase();
      if (g == null && m != null && s.source != SongSource.guess) {
        if (_titleFixes.containsKey(key)) {
          g = _titleFixes[key];
        } else {
          try {
            g = await fixSongTitle(m, s, current);
          } catch (_) {
            g = null; // no key credit, offline: plain searches still work
          }
          if (_titleFixes.length > 200) _titleFixes.clear();
          _titleFixes[key] = g;
          if (stale()) return;
        }
      }
      for (final x in g != null && g.isSong ? g.candidates : const <Song>[]) {
        if (x == s) continue; // already tried above
        match = await c.lookup(x) ?? await d?.lookup(x);
        looked = true;
        if (stale()) return;
        if (match != null) break;
      }
    }
    if (match?.cover != albumArt) {
      albumArt = match?.cover;
      notifyListeners();
    }
    // The same track on every service, so "Spotify" opens the song itself rather than a search.
    var links = <String, String>{};
    final page = match?.page, lc = linkClient;
    if (page != null) {
      links = lc == null ? {if (match?.appleUrl case final a?) 'apple': a, if (match?.deezerUrl case final z?) 'deezer': z} : await lc.links(page);
      if (stale()) return;
    }
    final found = match != null;
    final updated = s.copyWith(
      links: {...links, ...s.links},
      // An AI guess becomes "Identified" once a catalogue has it.
      source: found && s.source == SongSource.guess ? SongSource.identified : null,
      query: !found && g != null && g.isSong && g.query.isNotEmpty ? g.query : null,
      onCatalogue: found ? true : (looked ? false : null),
    );
    if (updated.source == s.source &&
        updated.query == s.query &&
        updated.onCatalogue == s.onCatalogue &&
        updated.links.length == s.links.length) {
      return;
    }
    song = updated;
    if (_songLog.isNotEmpty && _songLog.first == s) {
      _songLog = [updated, ..._songLog.skip(1)];
      _saveSongs();
    }
    notifyListeners();
  }

  void _saveSongs() => unawaited(store.setJson('skyband_songs', [for (final x in _songLog) x.toJson()]));

  /// Reads a stream's real channel layout (stereo or mono) once it plays.
  final StreamProbe? formatProbe;
  final Map<String, StreamFormat> _formats = {};
  final Set<String> _probing = {};

  /// Stereo / mono and the like for the playing station, once known.
  StreamFormat? get currentFormat => current == null ? null : _formats[current!.id];

  Future<void> _probeFormat(Station s) async {
    final p = formatProbe;
    if (p == null || _formats.containsKey(s.id) || !_probing.add(s.id)) return;
    try {
      final f = await p.probe(s);
      if (f != null && !_disposed) {
        _formats[s.id] = f;
        if (current == s) notifyListeners();
      }
    } finally {
      _probing.remove(s.id);
    }
  }
  final SongRecognizer? _builtInRecognizer;
  final Random _random;
  final DateTime Function() _now;
  final _subs = <StreamSubscription<Object?>>[];
  final _ready = Completer<void>();
  bool _notifyChecked = false;

  /// Null until checked. False means Android is hiding the playback notification, and with it the lock-screen controls.
  bool? lockScreenControls;

  /// The media session as skyband publishes it (set in main.dart from the audio handler).
  Map<String, String> Function()? sessionReport;

  /// Settings › Lock screen › Check: what skyband publishes and what Android reports, to copy and share.
  Future<Map<String, String>> lockScreenReport() async => {
        'skyband status': status.name,
        'Station': current?.name ?? 'none',
        ...?sessionReport?.call(),
        ...await (device?.diagnose() ?? Future.value(const <String, String>{})),
        'Errors': ErrorLog.entries.isEmpty ? 'none' : ErrorLog.entries.join(' | '),
      };

  /// A station that hasn't made a sound this long after tuning is treated as dead (and skipped if auto-skip is on).
  static const stallLimit = Duration(seconds: 12);

  /// A station that HAS played and then drops is reconnected after this long, never skipped.
  static const rebufferLimit = Duration(seconds: 25);
  static const maxReconnects = 2;
  static const tourStopSeconds = 45;
  static const webAppUrl = 'https://m4roon3d.github.io/skyband/';

  DateTime now() => _now();

  // ---------------------------------------------------------------- navigation
  /// Bottom navigation: 0 Map, 1 Discover, 2 Library.
  int tab = 0;

  void setTab(int i) {
    tab = i;
    notifyListeners();
  }

  // ---------------------------------------------------------------- appearance
  String themeId = 'midnight';
  bool followSun = false;
  String fontId = 'modern';
  MapView mapView = MapView.globe;
  bool shading = true;

  SkyPalette get palette {
    if (followSun) {
      final h = now().hour;
      return h >= 6 && h < 18 ? daylight : midnight;
    }
    return paletteById(themeId);
  }

  FontChoice get font => fontById(fontId);

  void setTheme(String id) {
    themeId = paletteById(id).id;
    followSun = false;
    unawaited(store.setString('skyband_theme', themeId));
    unawaited(store.setBool('skyband_follow_sun', false));
    notifyListeners();
  }

  void setFollowSun(bool v) {
    followSun = v;
    unawaited(store.setBool('skyband_follow_sun', v));
    notifyListeners();
  }

  void setFont(String id) {
    fontId = id;
    unawaited(store.setString('skyband_font', id));
    notifyListeners();
  }

  void setMapView(MapView v) {
    mapView = v;
    notifyListeners();
  }

  MapView get defaultMapView =>
      MapView.values.firstWhere((v) => v.name == store.getString('skyband_map_view'), orElse: () => MapView.globe);

  void setDefaultMapView(MapView v) {
    unawaited(store.setString('skyband_map_view', v.name));
    mapView = v;
    notifyListeners();
  }

  void setShading(bool v) {
    shading = v;
    unawaited(store.setBool('skyband_shading', v));
    notifyListeners();
  }

  // ---------------------------------------------------------------- home-screen widget
  /// Widget background opacity: 0 is fully clear (just text and controls on your wallpaper), 100 is solid.
  int widgetOpacity = 70;
  bool widgetGlow = true;

  void setWidgetOpacity(int v) {
    widgetOpacity = v.clamp(0, 100);
    unawaited(store.setInt('skyband_widget_opacity', widgetOpacity));
    notifyListeners();
  }

  void setWidgetGlow(bool v) {
    widgetGlow = v;
    unawaited(store.setBool('skyband_widget_glow', v));
    notifyListeners();
  }

  // ---------------------------------------------------------------- place + scope
  Place place = anchorPlaces.first;
  Scope scope = Scope.nearby;

  /// Where the last move came from: the map draws a flight arc from here.
  Place? flightFrom;

  /// Bumps on every move so the map animates once per move.
  int moveSeq = 0;

  LocalTime get localTime => localTimeAt(place, now());

  // ---------------------------------------------------------------- filters
  BandFilter band = BandFilter.all;
  String genre = 'all';
  SortMode sort = SortMode.smart;
  bool vibe = false;

  bool get filtersActive => band != BandFilter.all || genre != 'all' || sort != SortMode.smart || vibe;

  void setBand(BandFilter b) {
    band = b;
    notifyListeners();
  }

  void setGenre(String g) {
    genre = g;
    notifyListeners();
  }

  void setSort(SortMode s) {
    sort = s;
    notifyListeners();
  }

  void setVibe(bool v) {
    vibe = v;
    notifyListeners();
  }

  void resetFilters() {
    band = BandFilter.all;
    genre = 'all';
    sort = SortMode.smart;
    vibe = false;
    notifyListeners();
  }

  // ---------------------------------------------------------------- lists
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

  /// Moods load into the station sheet worldwide; this names the mood while it's showing.
  Mood? activeMood;

  // ---------------------------------------------------------------- player
  Station? current;
  List<Station> queue = const [];
  PlayerStatus status = PlayerStatus.idle;
  final Set<String> failed = {};
  final Set<String> verified = {};
  bool autoSkip = true;
  DateTime? sleepAt;
  String? nowPlayingText;
  String? message;
  Timer? _stallTimer;
  Timer? _sleepTimer;
  Timer? _statsTimer;
  Timer? _npTimer;
  int _loadSeq = 0;
  bool _disposed = false;

  /// Whether the current station has made a sound since it was tuned.
  bool _heard = false;
  int _reconnects = 0;

  bool get isPlaying => status == PlayerStatus.playing;
  bool get isBusy => status == PlayerStatus.loading;

  /// Buffering again after it already played: show "Reconnecting…" rather than "Tuning…".
  bool get reconnecting => _heard && isBusy;

  // ---------------------------------------------------------------- tour
  bool tourActive = false;
  int tourSecondsLeft = tourStopSeconds;
  List<Place> tourRoute = const [];
  Timer? _tourTimer;

  // ---------------------------------------------------------------- passport + stats
  List<PassportStamp> passport = const [];
  int statsTotal = 0;
  Map<String, int> statsDays = {};
  Map<String, StationStat> statsStations = {};
  Map<String, int> statsCountries = {};

  // ---------------------------------------------------------------- alarm + ambient
  DateTime? alarmAt;
  Timer? _alarmTimer;
  final Map<AmbientLayer, double> ambientLevels = {for (final l in AmbientLayer.values) l: 0};

  Future<void> init() async {
    _loadSaved();
    current = store.lastStation; // shown in the player bar, never autoplayed
    if (!_ready.isCompleted) _ready.complete();
    final a = store.getInt('skyband_alarm');
    if (a != null) _armAlarm(DateTime.fromMillisecondsSinceEpoch(a));
    _announceDigest();
    notifyListeners();
    // The daily copy: written on the first start of a new day (or after a change), never if nothing's due.
    if (autoBackupOn) unawaited(runAutoBackup());
    await loadStations();
  }

  /// Settings and collections from the store (on start, and again after a restore).
  void _loadSaved() {
    favorites = store.favorites;
    recent = store.recent;
    autoSkip = store.autoSkip;
    place = store.lastPlace ?? anchorPlaces.first;
    scope = store.lastScope;
    // Themes that were retired (Aurora, Saffron) fall back to Midnight.
    themeId = paletteById(store.getString('skyband_theme') ?? 'midnight').id;
    followSun = store.getBool('skyband_follow_sun') ?? false;
    fontId = store.getString('skyband_font') ?? 'modern';
    shading = store.getBool('skyband_shading') ?? true;
    widgetOpacity = (store.getInt('skyband_widget_opacity') ?? 70).clamp(0, 100);
    widgetGlow = store.getBool('skyband_widget_glow') ?? true;
    rewindOn = store.getBool('skyband_rewind') ?? true;
    if (store.getBool('skyband_adskip') ?? false) setAdSkip(true);
    djMode = DjMode.values.where((m) => m.name == store.getString('skyband_dj')).firstOrNull ?? DjMode.off;
    if (store.getBool('skyband_catcher') ?? false) setSongCatcher(true);
    _loadTaste();
    player.rewindEnabled = rewindOn;
    mapView = defaultMapView;
    _loadPassport();
    _loadStats();
    _loadSongs();
    _loadAgent();
  }

  // ---------------------------------------------------------------- station list
  List<Station> filtered(List<Station> list) {
    var out = band == BandFilter.all ? [...list] : list.where((s) => s.band.name == band.name).toList();
    if (genre != 'all') {
      final g = genre.toLowerCase();
      out = out.where((s) => '${s.tags} ${s.language} ${s.name}'.toLowerCase().contains(g)).toList();
    }
    final vibeTags = vibe ? localTime.vibeTags : const <String>[];
    double dist(Station s) => s.hasGeo ? angularDistance(place.lng, place.lat, s.lng!, s.lat!) : 999;
    int smart(Station s) {
      var r = s.reliability;
      final t = '${s.tags} ${s.name}'.toLowerCase();
      if (vibeTags.any(t.contains)) r += 18;
      if (s.band != Band.web) r += 8;
      return r;
    }

    int failedRank(Station s) => failed.contains(s.id) ? 1 : 0;
    out.sort((a, b) {
      final f = failedRank(a) - failedRank(b);
      if (f != 0) return f;
      return switch (sort) {
        SortMode.smart => smart(b) - smart(a) != 0 ? smart(b) - smart(a) : b.clicks - a.clicks,
        SortMode.likely => b.reliability - a.reliability,
        SortMode.popular => (b.clicks + b.votes) - (a.clicks + a.votes),
        SortMode.hifi => b.bitrate - a.bitrate != 0 ? b.bitrate - a.bitrate : b.reliability - a.reliability,
        SortMode.closest => dist(a).compareTo(dist(b)),
      };
    });
    return out;
  }

  List<Station> get visibleStations => filtered(stations);

  Future<void> loadStations({bool autoPlay = false}) async {
    final seq = ++_loadSeq;
    stationsStatus = LoadStatus.loading;
    notifyListeners();
    try {
      final mood = activeMood;
      final res = mood != null ? await api.byTag(mood.tag) : await api.stationsFor(place, scope);
      if (seq != _loadSeq || _disposed) return;
      // Stations you added yourself show up on the map in their country, alongside the directory's.
      final mine = mood != null
          ? const <Station>[]
          : favorites.where((f) => f.isCustom && f.hasGeo && (place.countryCode.isEmpty || f.countryCode == place.countryCode) && !res.contains(f)).toList();
      stations = [...mine, ...res];
      stationsStatus = LoadStatus.ready;
    } catch (_) {
      if (seq != _loadSeq || _disposed) return;
      stations = featuredStations; // the dial never goes silent: fall back to the free official streams
      stationsStatus = LoadStatus.error;
    }
    notifyListeners();
    if (autoPlay) await playBest();
  }

  Future<void> playBest() async {
    final list = visibleStations.where((s) => !failed.contains(s.id)).toList();
    if (list.isNotEmpty) await playFrom(list, list.first);
  }

  Future<void> setScope(Scope s) async {
    if (s == scope && stationsStatus != LoadStatus.error && activeMood == null) return;
    scope = s;
    activeMood = null;
    unawaited(store.setLastScope(s));
    await loadStations();
  }

  Future<void> setPlace(Place p, {Scope? withScope, bool autoPlay = false, bool arc = true}) async {
    if (arc && angularDistance(place.lng, place.lat, p.lng, p.lat) > 0.5) flightFrom = place;
    place = p;
    activeMood = null;
    moveSeq++;
    if (withScope != null) scope = withScope;
    unawaited(store.setLastPlace(p));
    unawaited(store.setLastScope(scope));
    await loadStations(autoPlay: autoPlay);
  }

  /// Tapping the map: tune to that spot, named by reverse geocoding when possible.
  Future<void> tuneTo(double lat, double lng) async {
    stopTour(silent: true);
    final named = await api.reverseGeocode(lat, lng);
    await setPlace(named ?? Place(city: 'Dropped pin', lat: lat, lng: lng), withScope: Scope.nearby);
  }

  /// True while "Near me" is looking for the phone's location (the button shows a spinner).
  bool locating = false;

  Future<bool> useMyLocation() async {
    final l = locate;
    if (l == null || locating) return false;
    locating = true;
    notifyListeners();
    ({double lat, double lng})? pos;
    String? problem;
    try {
      pos = await l();
    } on LocationIssue catch (e) {
      problem = e.message;
    } catch (_) {
      pos = null;
    }
    locating = false;
    if (pos == null) {
      _toast(problem ?? 'Couldn’t find your location. Tap the map to pick a place instead.');
      notifyListeners();
      return false;
    }
    await tuneTo(pos.lat, pos.lng);
    return true;
  }

  // ---------------------------------------------------------------- journeys (same rules as the web app)
  /// Prefers a country not yet in the passport, and never the one you're in.
  Place pickDestination() {
    final here = place.country;
    final others = anchorPlaces.where((p) => p.city != place.city).toList();
    final stamped = passport.map((c) => c.country.toLowerCase()).toSet();
    final fresh = others.where((p) => p.country != here && !stamped.contains(p.country.toLowerCase())).toList();
    final abroad = others.where((p) => p.country != here).toList();
    final pool = fresh.isNotEmpty ? fresh : (abroad.isNotEmpty ? abroad : others);
    return pool.isEmpty ? anchorPlaces.first : pool[_random.nextInt(pool.length)];
  }

  Future<void> spin() async {
    stopTour(silent: true);
    final p = pickDestination();
    _toast('Landed in ${p.city}, ${p.country}');
    await setPlace(p, withScope: Scope.city);
  }

  Place _pickWhere(bool Function(int hour) test) {
    final pool = anchorPlaces.where((p) => test(localTimeAt(p, now()).hour)).toList();
    final from = pool.isNotEmpty ? pool : anchorPlaces;
    return from[_random.nextInt(from.length)];
  }

  Future<void> followTheNight() async {
    stopTour(silent: true);
    final p = _pickWhere((h) => h >= 21 || h < 5);
    vibe = true;
    _toast('Follow the Night → ${p.city} (${localTimeAt(p, now()).label})');
    await setPlace(p, withScope: Scope.city, autoPlay: true);
  }

  Future<void> goldenHour() async {
    stopTour(silent: true);
    final p = _pickWhere((h) => (h >= 5 && h <= 8) || (h >= 16 && h <= 19));
    _toast('Golden Hour → ${p.city} (${localTimeAt(p, now()).label})');
    await setPlace(p, withScope: Scope.city, autoPlay: true);
  }

  Future<void> quickHop(Place p) async {
    stopTour(silent: true);
    tab = 0;
    await setPlace(p, withScope: Scope.city);
  }

  Future<void> tuneMood(Mood m) async {
    stopTour(silent: true);
    activeMood = m;
    tab = 0;
    _toast('${m.label} mood · worldwide');
    await loadStations(autoPlay: true);
  }

  void clearMood() {
    if (activeMood == null) return;
    activeMood = null;
    unawaited(loadStations());
  }

  // ---------------------------------------------------------------- World Tour
  Future<void> startTour() async {
    if (tourActive) return;
    tourActive = true;
    tourRoute = [place];
    tab = 0;
    notifyListeners();
    _tourTimer?.cancel();
    _tourTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      tourSecondsLeft--;
      if (tourSecondsLeft <= 0) {
        unawaited(nextTourStop());
      } else {
        notifyListeners();
      }
    });
    await nextTourStop();
  }

  Future<void> nextTourStop() async {
    if (!tourActive) return;
    tourSecondsLeft = tourStopSeconds;
    final themed = themedTour;
    Place next;
    if (themed != null) {
      final i = tourRoute.length - 1;
      if (i >= themed.stops.length) {
        stopTour(silent: true);
        themedTour = null;
        tourNote = null;
        _toast('${themed.title}: tour finished');
        return;
      }
      next = themed.stops[i].place;
      tourNote = themed.stops[i].note;
    } else {
      next = pickDestination();
    }
    tourRoute = [...tourRoute, next];
    _toast('${themed?.title ?? 'World Tour'} → ${next.city}${next.country.isEmpty ? '' : ', ${next.country}'}');
    await setPlace(next, withScope: Scope.city, autoPlay: true);
    _djOnTourStop(next);
  }

  // ----- themed tours
  /// A themed route from the AI ("Silk Road", "monsoon"); null for the usual random World Tour.
  ThemedTour? themedTour;

  /// Why this stop fits the theme.
  String? tourNote;
  bool tourPlanBusy = false;

  Future<bool> startThemedTour(String theme) async {
    final t = theme.trim();
    final m = textModel;
    if (t.isEmpty || tourPlanBusy) return false;
    if (m == null) {
      _toast('Themed tours need a Claude or Gemini key (Settings › AI agent)');
      notifyListeners();
      return false;
    }
    tourPlanBusy = true;
    notifyListeners();
    try {
      final plan = parseThemedTour(await m.ask(themedTourSystem, 'Theme: $t', maxTokens: 900), t);
      if (plan == null || _disposed) {
        _toast('Couldn’t plan a tour for “$t”. Try another theme.');
        return false;
      }
      stopTour(silent: true);
      themedTour = plan;
      tourNote = null;
      await startTour();
      return true;
    } on AgentException catch (e) {
      _toast(e.message);
      return false;
    } catch (_) {
      _toast('Couldn’t plan that tour');
      return false;
    } finally {
      tourPlanBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// [stopAudio]: End tour also pauses the radio; Stay here keeps it playing.
  void stopTour({bool silent = false, bool stopAudio = false}) {
    if (!tourActive) return;
    tourActive = false;
    themedTour = null;
    tourNote = null;
    _tourTimer?.cancel();
    _tourTimer = null;
    if (stopAudio) unawaited(player.pause());
    if (!silent) _toast(stopAudio ? 'World Tour ended' : 'Staying in ${place.city}');
    notifyListeners();
  }

  int get tourStopNumber => max(1, tourRoute.length - 1);

  // ---------------------------------------------------------------- AIR + search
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

  /// Station search: names and tags worldwide.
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

  /// Flies to a typed place (built-in cities first, then the geocoder). False when it isn't a place.
  Future<bool> goToPlace(String q) async {
    final query = q.trim().toLowerCase();
    Place? hit;
    for (final p in anchorPlaces) {
      if (p.city.toLowerCase() == query) hit = p;
    }
    hit ??= await api.geocode(q.trim());
    if (hit == null) return false;
    stopTour(silent: true);
    tab = 0;
    _toast('Tuned: ${hit.city}${hit.country.isEmpty ? '' : ', ${hit.country}'}');
    await setPlace(hit, withScope: Scope.city);
    return true;
  }

  // ---------------------------------------------------------------- playback
  /// Plays [s] with [list] as the next/previous queue (so lock-screen skip stays in the same list).
  Future<void> playFrom(List<Station> list, Station s) async {
    final base = list.contains(s) ? list : [s, ...list];
    final i = base.indexOf(s);
    final start = max(0, i - 40);
    queue = base.sublist(start, min(base.length, start + 100));
    current = s;
    moodQueue = null;
    _playStartedAt = null;
    _resetCaptions();
    status = PlayerStatus.loading;
    nowPlayingText = null;
    song = null;
    albumArt = null;
    _artSeq++;
    _heard = false;
    _reconnects = 0;
    _remember(s);
    _onStatus(PlayerStatus.loading); // arms the "didn't start" guard right away
    await player.load(queue, queue.indexOf(s));
    await player.play();
  }

  Future<void> togglePlay() async {
    final c = current;
    if (c == null) {
      await playBest();
      return;
    }
    if (isPlaying || isBusy) {
      await player.pause();
    } else if (queue.isEmpty || !queue.contains(c)) {
      await playFrom([c], c);
    } else {
      await player.play();
    }
  }

  Future<void> next() {
    _noteSkip();
    return player.next();
  }
  Future<void> previous() => player.previous();

  // ---------------------------------------------------------------- lock screen, headset, widget
  /// The first time something plays, make sure Android lets the playback notification show:
  /// on Android 13+ that needs the notification permission, and the lock-screen player is built from it.
  /// Asks once; after that, Settings shows the state and a way to turn it on.
  Future<void> ensureLockScreenControls() async {
    final d = device;
    if (d == null) return;
    var on = await d.notificationsEnabled();
    if (!on && store.getBool('skyband_asked_notifications') != true) {
      unawaited(store.setBool('skyband_asked_notifications', true));
      on = await d.requestNotifications();
    }
    lockScreenControls = on;
    notifyListeners();
  }

  /// From Settings: ask again, or open the system page when Android won't ask any more.
  Future<void> fixLockScreenControls() async {
    final d = device;
    if (d == null) return;
    if (!await d.requestNotifications()) await d.openNotificationSettings();
    lockScreenControls = await d.notificationsEnabled();
    notifyListeners();
  }

  /// Re-reads the setting (when coming back from system settings).
  Future<void> refreshLockScreenControls() async {
    final d = device;
    if (d == null) return;
    lockScreenControls = await d.notificationsEnabled();
    notifyListeners();
  }

  /// Commands from the lock screen, notification, headset and home-screen widget.
  Future<void> handleRemote(String command) async {
    // A widget tap can open the app with "play" before the saved station is loaded.
    if (!_ready.isCompleted) await _ready.future;
    switch (command) {
      case 'toggle':
        await togglePlay();
      case 'play':
        if (!isPlaying && !isBusy) await togglePlay();
      case 'pause':
        if (isPlaying || isBusy) await player.pause();
      case 'stop':
        stopTour(silent: true);
        await player.stop();
      case 'quit': // swiped away from recents: everything goes quiet
        quit();
        await player.stop();
      case 'next':
        await next();
      case 'previous':
        await previous();
      case 'favorite':
        final c = current;
        if (c != null) toggleFavorite(c);
      default:
        if (command.startsWith('link:')) await openSharedLink(command.substring(5));
    }
  }

  // ---------------------------------------------------------------- listen together
  /// Opens a shared link (from a friend): their place on the map, and their station, playing.
  Future<void> openSharedLink(String params) async {
    Map<String, String> p;
    try {
      p = Uri.splitQueryString(params.startsWith('#') ? params.substring(1) : params);
    } catch (_) {
      return;
    }
    final la = double.tryParse(p['la'] ?? ''), lo = double.tryParse(p['lo'] ?? '');
    final cc = RegExp(r'^[A-Za-z]{2}$').hasMatch(p['cc'] ?? '') ? p['cc']!.toUpperCase() : '';
    final hasPlace = la != null && lo != null && la.abs() <= 90 && lo.abs() <= 180;
    if (hasPlace) {
      stopTour(silent: true);
      unawaited(setPlace(Place(city: (p['c'] ?? 'Shared place').trim(), country: (p['co'] ?? '').trim(), countryCode: cc, lat: la, lng: lo)));
    }
    final id = (p['u'] ?? '').trim();
    final stream = (p['s'] ?? '').trim();
    Station? st = id.isEmpty ? null : [...featuredStations, ...favorites, ...recent, ...stations].where((x) => x.id == id).firstOrNull;
    if (st == null && RegExp(r'^https?://', caseSensitive: false).hasMatch(stream)) {
      final name = (p['n'] ?? '').trim();
      st = Station(
        id: id.isNotEmpty ? id : 'shared-${stream.hashCode.toUnsigned(32).toRadixString(16)}',
        name: name.isEmpty ? (Uri.tryParse(stream)?.host ?? 'Shared station') : name,
        url: stream,
        country: hasPlace ? (p['co'] ?? '') : '',
        countryCode: hasPlace ? cc : '',
        region: hasPlace ? (p['c'] ?? '') : '',
        lat: hasPlace ? la : null,
        lng: hasPlace ? lo : null,
      );
    }
    if (st == null) {
      _toast(id.isEmpty ? 'Opened a shared place' : 'That shared station isn’t available any more');
      notifyListeners();
      return;
    }
    await playFrom([st], st);
    _toast('Listening together: ${st.name}');
    notifyListeners();
  }

  // ---------------------------------------------------------------- cast
  /// Google Cast (Chromecast, Nest, Cast TVs). Null in tests and where there's no Cast.
  final Caster? caster;
  List<CastDevice> castDevices = const [];
  CastStatus castStatus = const CastStatus();
  bool get casting => castStatus.connected;
  String? _castLoadedId;
  bool? _castSentPlaying;

  /// The phone's own volume: silent while casting (the TV or speaker plays), otherwise [v].
  Future<void> _localVolume(double v) => player.setVolume(casting ? 0 : v);

  void setCastDiscovery(bool on) {
    unawaited(caster?.discover(on));
    if (!on && !casting) castDevices = const [];
  }

  Future<void> castTo(CastDevice d) async {
    final ok = await caster?.connect(d.id) ?? false;
    _toast(ok ? 'Connecting to ${d.name}…' : 'Couldn’t reach ${d.name}');
    notifyListeners();
  }

  Future<void> stopCasting() async {
    await caster?.disconnect();
  }

  void _onCastStatus(CastStatus s) {
    final was = castStatus.connected;
    castStatus = s;
    if (s.connected && !was) {
      _castLoadedId = null;
      _castSentPlaying = null;
      unawaited(player.setVolume(0)); // the phone stays in step, silently, so the controls keep working
      _toast('Casting to ${s.device}');
      _castSync();
    } else if (!s.connected && was) {
      _castLoadedId = null;
      unawaited(player.setVolume(1));
      _toast('Stopped casting');
    }
    if (!_disposed) notifyListeners();
  }

  /// Keeps the Cast device on the same station, playing or paused, as the app.
  void _castSync() {
    final k = caster;
    final c = current;
    if (k == null || !casting || c == null) return;
    if (c.id != _castLoadedId) {
      _castLoadedId = c.id;
      _castSentPlaying = true;
      unawaited(k.load(
        url: c.url,
        title: c.name,
        subtitle: [if (song != null) song!.display, if (c.place.isNotEmpty) c.place].join(' · '),
        art: albumArt?.toString() ?? (c.favicon.startsWith('https') ? c.favicon : null),
        contentType: castContentType(c.codec, c.url),
      ));
      return;
    }
    final want = isPlaying || isBusy;
    if (_castSentPlaying != want) {
      _castSentPlaying = want;
      unawaited(want ? k.play() : k.pause());
    }
  }


  /// Stops all sound and background work: World Tour, captions, the ambient mixer, sleep timer; saves stats.
  void quit() {
    stopTour(silent: true);
    if (translating) setTranslate(false);
    unawaited(ambient?.stopAll());
    for (final l in AmbientLayer.values) {
      ambientLevels[l] = 0;
    }
    _cancelSleep();
    _adReturn?.cancel();
    _adOrigin = null;
    adNote = null;
    _saveStats();
  }

  /// False while skyband is in the background (screen off, another app, Android Auto). Captions pause then:
  /// they download a second copy of the stream and send it to Gemini every 15 s, and nobody can read them.
  bool foreground = true;

  void setForeground(bool on) {
    if (on == foreground) return;
    foreground = on;
    if (!on) {
      _saveStats();
      // Leaving the app: write a pending automatic backup now rather than in a minute.
      if (autoBackupOn) unawaited(runAutoBackup());
    }
  }

  void _onIndex(int? i) {
    if (i == null || i < 0 || i >= queue.length) return;
    final s = queue[i];
    if (s == current) return;
    current = s;
    _playStartedAt = null;
    _resetCaptions();
    nowPlayingText = null;
    song = null;
    albumArt = null;
    _artSeq++;
    _heard = false;
    _reconnects = 0;
    _remember(s);
    notifyListeners();
  }

  void _onStatus(PlayerStatus s) {
    status = s;
    final playing = current;
    if (s == PlayerStatus.playing && playing != null) unawaited(_probeFormat(playing));
    if (s == PlayerStatus.playing && !_notifyChecked) {
      _notifyChecked = true;
      unawaited(ensureLockScreenControls());
    }
    _stallTimer?.cancel();
    final c = current;
    if (s == PlayerStatus.loading && c != null) {
      // Only a station that never started can be "not responding"; one that played gets reconnected.
      // Either way, check what the engine is really doing first: never act on a stale "loading".
      _stallTimer = _heard
          ? Timer(rebufferLimit, () => _ifStillLoading(() => _reconnect(c)))
          : Timer(stallLimit, () => _ifStillLoading(() => _fail(c, 'not responding')));
      _startWatchdog();
    } else if (s == PlayerStatus.error && c != null) {
      _heard ? _reconnect(c) : _fail(c, 'offline');
    } else if (s == PlayerStatus.playing && c != null) {
      if (!_heard) _playStartedAt = now();
      _heard = true;
      _reconnects = 0;
      failed.remove(c.id);
      verified.add(c.id);
      _stamp(c);
      _startStats();
      _startNowPlaying(c);
    }
    if (s != PlayerStatus.playing) {
      _statsTimer?.cancel();
      _statsTimer = null;
      _saveStats();
    }
    if (!_disposed) notifyListeners();
  }

  Timer? _watchdog;

  /// While "Tuning…" shows, re-check the engine every 2 s so the label can't get stuck if an event is missed.
  void _startWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer.periodic(const Duration(seconds: 2), (t) {
      if (_disposed || status != PlayerStatus.loading) {
        t.cancel();
        return;
      }
      final real = player.currentStatus;
      if (real == PlayerStatus.playing) {
        t.cancel();
        _onStatus(PlayerStatus.playing);
      }
    });
  }

  void _ifStillLoading(void Function() act) {
    final real = player.currentStatus;
    if (real == PlayerStatus.playing) {
      _onStatus(PlayerStatus.playing);
      return;
    }
    act();
  }

  /// The stream dropped after playing: reload the same station, a couple of times, never skip.
  void _reconnect(Station s) {
    if (current != s || _disposed) return;
    if (_reconnects >= maxReconnects) {
      status = PlayerStatus.error;
      _toast('Lost the signal on ${s.name}');
      unawaited(player.stop());
      notifyListeners();
      return;
    }
    _reconnects++;
    _toast('Reconnecting to ${s.name}…');
    final i = queue.indexOf(s);
    unawaited(() async {
      await player.load(queue.isEmpty ? [s] : queue, i < 0 ? 0 : i);
      await player.play();
    }());
    notifyListeners();
  }

  void _fail(Station s, String why) {
    if (current != s) return;
    // A saved station that won't start: look for a working copy of it before giving up.
    if (isFavorite(s) && !s.isFeatured && !s.isCustom && _repairTried.add(s.id)) {
      failed.add(s.id);
      verified.remove(s.id);
      unawaited(_repair(s, why));
      return;
    }
    _giveUp(s, why);
  }

  void _giveUp(Station s, String why) {
    if (current != s) return;
    failed.add(s.id);
    verified.remove(s.id);
    final i = queue.indexOf(s);
    final canSkip = autoSkip && i >= 0 && i < queue.length - 1;
    _toast(canSkip ? '${s.name} didn’t start ($why), trying the next station' : '${s.name} didn’t start ($why)');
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

  // ---------------------------------------------------------------- the song on the air
  /// What's playing, when known: from the stream's own title, a station feed, or recognition.
  Song? song;

  /// True while a sample is being recorded and identified.
  bool identifying = false;

  /// Songs heard or identified, newest first (kept, and included in backups).
  List<Song> get songLog => _songLog;
  List<Song> _songLog = [];

  void _setSong(Song? s, {SongGuess? guess}) {
    if (sleepAfterSong && _fadeTimer == null && song != null && s != null && s.display != song!.display && guess == null) {
      sleepAfterSong = false;
      sleepAt = now().add(const Duration(seconds: 8));
      _startFade(over: const Duration(seconds: 8));
    }
    if (s?.display != song?.display || guess != null) {
      albumArt = null;
      _artSeq++;
      if (s != null) unawaited(_findArt(s, guess: guess));
      if (s != null && guess == null) _djOnSong(s, song);
    }
    song = s;
    nowPlayingText = s?.display;
    if (s != null && (_songLog.isEmpty || _songLog.first != s)) {
      _logHeard(s);
      _songLog = [s, ..._songLog.where((x) => x != s)].take(100).toList();
      _saveSongs();
    }
  }

  void _loadSongs() {
    final raw = store.getJson('skyband_songs');
    _songLog = [
      if (raw is List)
        for (final m in raw.whereType<Map>())
          if (Song.fromJson(m) case final s?) s,
    ];
  }

  void clearSongLog() {
    _songLog = [];
    unawaited(store.setJson('skyband_songs', <Object>[]));
    notifyListeners();
  }

  void _onStreamTitle(String? raw) {
    final c = current;
    if (c == null || _disposed) return;
    if (adSkip) _titleForAds(raw, c);
    // A station's official feed is more reliable; the stream title fills in everywhere else.
    if (nowPlayingSource(c) != null && song?.source == SongSource.feed) return;
    final t = cleanStreamTitle(raw, c);
    if (t == null) {
      if (song?.source == SongSource.stream) {
        song = null;
        albumArt = null;
        _artSeq++;
        nowPlayingText = null;
        notifyListeners();
      }
      return;
    }
    final s = Song.parse(t);
    if (s == song && (song?.source == SongSource.identified || song?.source == SongSource.guess)) return;
    if (s.display == song?.display) return;
    _setSong(s);
    notifyListeners();
  }

  /// The API token for song recognition: set in Settings, or built in at release time.
  String get recognitionToken => store.getString('skyband_audd_token') ?? '';

  void setRecognitionToken(String t) {
    unawaited(store.setString('skyband_audd_token', t.trim()));
    notifyListeners();
  }

  /// Which service "What's this song?" uses: 'audiotag' (free up to 3 hours a month) or 'audd'.
  String get recognitionService => store.getString('skyband_recognizer') ?? 'audiotag';

  String recognitionKey(String service) =>
      store.getString(service == 'audd' ? 'skyband_audd_token' : 'skyband_audiotag_key') ?? '';

  /// Saves the key for [service] and makes it the one in use.
  void setRecognition(String service, String key) {
    unawaited(store.setString(service == 'audd' ? 'skyband_audd_token' : 'skyband_audiotag_key', key.trim()));
    unawaited(store.setString('skyband_recognizer', service));
    notifyListeners();
  }

  SongRecognizer? get recognizer {
    SongRecognizer? make(String svc) {
      final k = recognitionKey(svc);
      if (k.isEmpty) return null;
      return svc == 'audd' ? AuddRecognizer(k) : AudioTagRecognizer(k);
    }

    final chosen = recognitionService;
    return make(chosen) ?? make(chosen == 'audd' ? 'audiotag' : 'audd') ?? _builtInRecognizer;
  }

  /// A recognition service key, or a Gemini key (the AI listens), turns on "What's this song?".
  bool get canIdentify => sampler != null && current != null && (recognizer != null || audioModel != null);

  /// True when "What's this song?" will ask the AI (no recognition service, or as its backup).
  bool get identifyWithAi => audioModel != null;

  /// "What's this song?": records ~15 s of the station's own stream (no microphone, so headphones are fine).
  /// A recognition service (AudioTag or AudD) tries first when it has a key; then Gemini listens and names
  /// it, with a line of the lyrics. The AI's answer is checked against Apple Music and Deezer before it's
  /// called "Identified"; otherwise it shows as a best guess.
  /// [quiet]: the song catcher asking in the background (no messages).
  Future<void> identifySong({bool quiet = false}) async {
    void say(String m) {
      if (!quiet) _toast(m);
    }

    final c = current, smp = sampler, rec = recognizer, m = audioModel;
    if (c == null || smp == null || (rec == null && m == null) || identifying) return;
    final mime = audioMime(c);
    identifying = true;
    notifyListeners();
    String? failure;
    try {
      final seconds = max(rec?.sampleSeconds ?? 0, m != null && mime != null ? 15 : 0);
      final audio = await smp.sample(c, seconds: seconds);
      if (rec != null) {
        try {
          final found = await rec.identify(audio);
          if (_disposed || current != c) return;
          if (found != null) {
            _setSong(found);
            say('Found it: ${found.display}');
            return;
          }
          failure = '${rec.name} couldn’t identify this one';
        } on RecognizeException catch (e) {
          failure = e.message;
        }
      }
      if (m == null) {
        say(failure == null || failure.endsWith('this one') ? 'Couldn’t identify this one. Try again in a bit.' : failure);
        return;
      }
      if (mime == null) {
        say('The AI can’t listen to this station’s stream type (HLS) yet');
        return;
      }
      final recent = [for (final x in _songLog) if (x.source != SongSource.guess) x];
      final g = parseSongGuess(await m.listen(audio, mime, identifyPrompt(c, onAir: song, recent: recent)));
      if (_disposed || current != c) return;
      if (g == null) {
        say('The AI didn’t give an answer. Try again in a bit.');
      } else if (!g.isSong) {
        say('That’s talk or an ad right now. Try again during a song.');
      } else if (!g.named && g.lyric.isEmpty) {
        say('The AI couldn’t name this one. Try again in a bit.');
      } else {
        final guessed = g.toSong();
        _setSong(guessed, guess: g);
        say(g.named ? 'Best guess: ${guessed.display}. Checking streaming services…' : 'Unknown song. Search by the lyrics it heard.');
      }
    } on AgentException catch (e) {
      say(e.message);
    } on RecognizeException catch (e) {
      say(e.message);
    } catch (_) {
      say('Song recognition failed');
    } finally {
      identifying = false;
      if (!_disposed) notifyListeners();
    }
  }

  // ---------------------------------------------------------------- AI agent
  /// Set in tests; otherwise the model comes from the keys in Settings › AI agent.
  final AiModel? _aiOverride;

  static const claudeKeyPref = 'skyband_claude_key';
  static const geminiKeyPref = 'skyband_gemini_key';

  String get claudeKey => store.getString(claudeKeyPref) ?? '';
  String get geminiKey => store.getString(geminiKeyPref) ?? '';

  void setAgentKeys({required String claude, required String gemini}) {
    unawaited(store.setString(claudeKeyPref, claude.trim()));
    unawaited(store.setString(geminiKeyPref, gemini.trim()));
    notifyListeners();
  }

  /// The model for text jobs (mood plans, digest notes, "same station?"): Claude if its key is set, else Gemini.
  AiModel? get textModel {
    final o = _aiOverride;
    if (o != null) return o;
    if (claudeKey.isNotEmpty) return ClaudeModel(claudeKey);
    if (geminiKey.isNotEmpty) return GeminiModel(geminiKey);
    return null;
  }

  /// The model that listens, for talk-radio captions (Gemini only).
  AiModel? get audioModel {
    final o = _aiOverride;
    if (o != null) return o.hearsAudio ? o : null;
    return geminiKey.isEmpty ? null : GeminiModel(geminiKey);
  }

  bool get agentOn => textModel != null;

  /// Stations you skipped within a minute of them starting. Mood queues leave them out.
  Set<String> skipped = {};
  DateTime? _playStartedAt;

  void _noteSkip() {
    final c = current, at = _playStartedAt;
    if (c == null || at == null || !isPlaying) return;
    if (now().difference(at) > const Duration(seconds: 60)) return;
    skipped = {...skipped.where((id) => id != c.id), c.id};
    if (skipped.length > 300) skipped = skipped.skip(skipped.length - 300).toSet();
    unawaited(store.setJson('skyband_skipped', skipped.toList()));
  }

  void _loadAgent() {
    final sk = store.getJson('skyband_skipped');
    skipped = {if (sk is List) for (final x in sk) '$x'};
    final raw = store.getJson('skyband_heard');
    heard = [if (raw is List) for (final j in raw) ?HeardSong.fromJson(j)];
  }

  // ----- 1. ask for a mood
  bool moodBusy = false;

  /// The label of the queue a mood request started (shown on the map and in Now Playing).
  String? moodQueue;

  /// "calm instrumental for a rainy drive" → tags, languages and countries → a short queue, started.
  /// Works without a key too, from known words only. False when nothing matched.
  Future<bool> askMood(String request) async {
    final text = request.trim();
    if (text.isEmpty || moodBusy) return false;
    moodBusy = true;
    notifyListeners();
    try {
      var plan = MoodPlan.guess(text);
      final m = textModel;
      if (m != null) {
        try {
          final j = extractJson(await m.ask(MoodPlan.system, text, maxTokens: 300));
          if (j != null) {
            final p = MoodPlan.fromJson(j, fallbackLabel: plan.label);
            if (!p.isEmpty) plan = p;
          }
        } on AgentException catch (e) {
          _toast('${e.message}. Using a simple match instead.');
        } catch (_) {/* the word match below still works */}
      }
      if (plan.isEmpty) {
        _toast('Couldn’t turn “$text” into a mood. Try a genre, language or feeling.');
        return false;
      }
      List<Station> found;
      try {
        found = await api.searchMany(plan.queries());
      } catch (_) {
        _toast('Couldn’t reach the station directory');
        return false;
      }
      final picks = rankForMood(plan, found, skipped: skipped, failed: failed);
      if (_disposed) return false;
      if (picks.isEmpty) {
        _toast('No stations matched “$text”');
        return false;
      }
      stopTour(silent: true);
      final label = plan.label.isEmpty ? text : plan.label;
      _toast('$label · ${picks.length} ${picks.length == 1 ? 'station' : 'stations'} queued');
      await playFrom(picks, picks.first);
      moodQueue = label;
      return true;
    } finally {
      moodBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  // ----- 2. remember what you heard
  /// Every song heard, newest first, for 60 days (kept on this phone and in backups).
  List<HeardSong> heard = [];

  void _logHeard(Song s) {
    final c = current;
    final t = now();
    final last = heard.firstOrNull;
    if (last != null && last.display.toLowerCase() == s.display.toLowerCase() && t.difference(last.at) < const Duration(minutes: 20)) return;
    final cutoff = t.subtract(const Duration(days: 60));
    heard = [
      HeardSong(title: s.title, artist: s.artist, at: t, station: c?.name ?? '', country: c?.country ?? '', tags: c?.tags ?? ''),
      ...heard.where((h) => h.at.isAfter(cutoff)),
    ].take(3000).toList();
    unawaited(store.setJson('skyband_heard', [for (final h in heard) h.toJson()]));
  }

  WeeklyDigest get digest => WeeklyDigest.of(heard, now());

  /// A model's one-line description of the week, cached per week.
  String? get digestNote {
    final j = store.getJson('skyband_digest_note');
    return j is Map && j['week'] == weekKey(now()) && j['text'] is String ? j['text'] as String : null;
  }

  bool digestBusy = false;

  Future<void> describeWeek() async {
    final d = digest, m = textModel;
    if (d.isEmpty || m == null || digestBusy) return;
    digestBusy = true;
    notifyListeners();
    try {
      final text = (await m.ask(WeeklyDigest.system, d.prompt, maxTokens: 120)).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isNotEmpty) await store.setJson('skyband_digest_note', {'week': weekKey(now()), 'text': text});
    } on AgentException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('Couldn’t describe the week');
    } finally {
      digestBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// True when last week's digest is new (a new week started since it was last seen).
  bool get digestReady => digest.tracks.length >= 3 && store.getString('skyband_digest_seen') != weekKey(now());

  void markDigestSeen() {
    unawaited(store.setString('skyband_digest_seen', weekKey(now())));
    notifyListeners();
  }

  void _announceDigest() {
    if (digestReady && store.getString('skyband_digest_told') != weekKey(now())) {
      unawaited(store.setString('skyband_digest_told', weekKey(now())));
      _toast('Your weekly listening digest is ready in Library');
    }
  }

  // ----- 3. fix dead stations
  final Set<String> _repairTried = {};

  /// Stations swapped in for dead saved ones this session (old id → new station), for the message.
  final Map<String, Station> repaired = {};

  Future<void> _repair(Station dead, String why) async {
    _toast('${dead.name} didn’t start ($why). Looking for a working stream…');
    notifyListeners();
    Station? fix;
    try {
      final found = <Station>[
        ...await api.search(dead.name),
        if (dead.countryCode.isNotEmpty)
          ...await api.searchMany([
            {'name': dead.name, 'countrycode': dead.countryCode, 'limit': '40'},
          ]),
      ];
      final c = findReplacements(dead, found, exclude: failed);
      fix = c.same.firstOrNull;
      final m = textModel;
      if (fix == null && c.maybe.isNotEmpty && m != null) {
        try {
          fix = pickMatch(await m.ask(sameStationSystem, sameStationPrompt(dead, c.maybe), maxTokens: 60), c.maybe);
        } catch (_) {/* no model answer: no swap */}
      }
    } catch (_) {
      fix = null;
    }
    if (_disposed || current != dead) return;
    if (fix == null) {
      _giveUp(dead, why);
      return;
    }
    final r = fix;
    _repairTried.add(r.id);
    repaired[dead.id] = r;
    favorites = [for (final f in favorites) f == dead ? r : f];
    unawaited(store.setFavorites(favorites));
    final q = [for (final s in queue) s == dead ? r : s];
    _toast('Fixed “${dead.name}”: found a working stream and updated your saved station');
    await playFrom(q.contains(r) ? q : [r], r);
  }

  // ----- 4. translate talk radio
  /// Captions on: every ~15 s a sample of the stream goes to Gemini, which transcribes and translates speech.
  bool translating = false;

  /// Newest first, at most 4.
  List<Caption> captions = [];
  bool captionMusic = false;
  bool captionBusy = false;
  int _captionSeq = 0;

  bool get canTranslate => sampler != null && audioModel != null;

  void _resetCaptions() {
    captions = [];
    captionMusic = false;
  }

  void setTranslate(bool on) {
    if (on == translating) return;
    final c = current;
    if (on && (c == null || !canTranslate)) return;
    if (on && audioMime(c!) == null) {
      _toast('This station’s stream type (HLS) can’t be captioned yet');
      return;
    }
    translating = on;
    _resetCaptions();
    final seq = ++_captionSeq;
    if (on) unawaited(_captionLoop(seq));
    notifyListeners();
  }

  Future<void> _captionLoop(int seq) async {
    var errors = 0;
    bool live() => !_disposed && translating && seq == _captionSeq;
    while (live()) {
      final s = current, smp = sampler, m = audioModel;
      if (s == null || smp == null || m == null) break;
      if (!isPlaying || !foreground) {
        await Future<void>.delayed(const Duration(seconds: 2));
        continue;
      }
      final mime = audioMime(s);
      if (mime == null) {
        await Future<void>.delayed(const Duration(seconds: 3));
        continue;
      }
      captionBusy = true;
      notifyListeners();
      try {
        final audio = await smp.sample(s, seconds: 15);
        final cap = parseCaption(await m.listen(audio, mime, captionPrompt));
        if (!live() || current != s) continue;
        errors = 0;
        if (cap != null) {
          captionMusic = cap.music;
          if (!cap.music) captions = [cap, ...captions].take(4).toList();
        }
      } catch (e) {
        if (!live()) break;
        errors++;
        if (errors >= 2) {
          translating = false;
          _toast(e is AgentException ? 'Captions stopped: ${e.message}' : e is RecognizeException ? 'Captions stopped: ${e.message}' : 'Captions stopped: couldn’t sample the stream');
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 3));
      } finally {
        captionBusy = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  // ---------------------------------------------------------------- for you
  /// Stations like the ones you save and play, with a reason each. Empty until [loadSuggestions].
  List<Suggestion> suggestions = [];
  LoadStatus suggestionsStatus = LoadStatus.idle;
  int _suggestSeq = 0;

  TasteProfile get taste => TasteProfile.from(
        favorites: favorites,
        recent: recent,
        secondsById: {for (final e in statsStations.entries) e.key: e.value.seconds},
      );

  /// True once there's enough listening to suggest from.
  bool get canSuggest => !taste.isEmpty;

  /// Finds stations like the ones you play. [force] fetches again even if suggestions are loaded.
  Future<void> loadSuggestions({bool force = false}) async {
    if (!force && (suggestionsStatus == LoadStatus.loading || suggestionsStatus == LoadStatus.ready && suggestions.isNotEmpty)) return;
    final profile = taste;
    if (profile.isEmpty) {
      suggestions = [];
      suggestionsStatus = LoadStatus.ready;
      notifyListeners();
      return;
    }
    final seq = ++_suggestSeq;
    suggestionsStatus = LoadStatus.loading;
    notifyListeners();
    try {
      final found = await api.searchMany(profile.queries());
      if (seq != _suggestSeq || _disposed) return;
      suggestions = rankSuggestions(
        profile,
        found,
        knownIds: {for (final s in favorites) s.id, for (final s in recent) s.id},
        failedIds: failed,
      );
      suggestionsStatus = LoadStatus.ready;
    } catch (_) {
      if (seq != _suggestSeq || _disposed) return;
      suggestionsStatus = LoadStatus.error;
    }
    notifyListeners();
  }

  /// "More like this": stations similar to one station.
  Future<List<Suggestion>> similarTo(Station s) async {
    final profile = TasteProfile.from(favorites: [s], recent: const []);
    if (profile.tags.isEmpty && profile.languages.isEmpty) return const [];
    try {
      final found = await api.searchMany(profile.queries());
      return rankSuggestions(profile, found, knownIds: {s.id}, failedIds: failed, limit: 20);
    } catch (_) {
      return const [];
    }
  }

  // ----- 5. what did I miss?
  bool catchUpBusy = false;
  CatchUp? catchUp;

  /// Needs a Gemini key and the station in the rewind memory (MP3/AAC).
  bool get canCatchUp => audioModel != null && current != null && player.rewind != null;

  /// Sends the last [minutes] you heard (from the rewind memory) to Gemini for a short summary, translated to English.
  Future<CatchUp?> whatDidIMiss(int minutes) async {
    final c = current, m = audioModel;
    if (c == null || m == null || catchUpBusy) return null;
    final a = player.recentAudio(Duration(minutes: minutes));
    if (a == null) {
      _toast(player.rewind == null ? 'This station isn’t kept in memory (that works for MP3 and AAC streams)' : 'Listen a little longer first');
      notifyListeners();
      return null;
    }
    catchUpBusy = true;
    notifyListeners();
    try {
      final mins = (a.length.inSeconds / 60).ceil().clamp(1, 60);
      final r = parseCatchUp(await m.listen(a.bytes, a.mime, catchUpPrompt(c, mins)), c, mins);
      catchUp = r;
      if (r == null || r.isEmpty) _toast('Nothing to summarise in that stretch');
      return r;
    } on AgentException catch (e) {
      _toast(e.message);
      return null;
    } catch (_) {
      _toast('Couldn’t summarise that');
      return null;
    } finally {
      catchUpBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  // ----- 6. song meaning
  bool meaningBusy = false;
  SongMeaning? meaning;

  bool get canExplainSong => audioModel != null && current != null && (player.rewind != null || (sampler != null && audioMime(current!) != null));

  /// What the song is about, and the lines heard translated (Gemini listens to ~20 s).
  Future<SongMeaning?> explainSong() async {
    final c = current, m = audioModel, smp = sampler;
    if (c == null || m == null || meaningBusy) return null;
    meaningBusy = true;
    notifyListeners();
    try {
      // The rewind memory holds exactly what you just heard; otherwise take a fresh sample of the stream.
      final mem = player.recentAudio(const Duration(seconds: 20), minimum: const Duration(seconds: 8));
      final mime = mem?.mime ?? audioMime(c);
      if (mem == null && (smp == null || mime == null)) {
        _toast('This station’s stream type can’t be sent to the AI');
        return null;
      }
      final bytes = mem?.bytes ?? await smp!.sample(c, seconds: 20);
      final r = parseSongMeaning(await m.listen(bytes, mime!, songMeaningPrompt(c, song?.display)));
      meaning = r;
      if (r == null) _toast('Couldn’t make out this song');
      return r;
    } on AgentException catch (e) {
      _toast(e.message);
      return null;
    } catch (_) {
      _toast('Couldn’t listen to the song');
      return null;
    } finally {
      meaningBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  // ----- 7. skip ads and chatter
  /// When a music station goes to an ad break (or long talk), hop to a similar station and come back after 3 minutes.
  bool adSkip = false;

  /// Shown while hopped: "Ad break on X · back in 3 min".
  String? adNote;
  Station? _adOrigin;
  List<Station>? _adOriginQueue;
  Set<String> _hopIds = {};
  Timer? _adReturn;
  Timer? _adCheck;
  DateTime? _lastHop;
  bool _adChecking = false;

  /// Stations that have shown a real song title this session. Only those are trusted when their title turns
  /// into the station name (a break); some stations show their name all the time.
  final Set<String> _titled = {};
  static const adHopFor = Duration(minutes: 3);

  void setAdSkip(bool on) {
    adSkip = on;
    unawaited(store.setBool('skyband_adskip', on));
    _adCheck?.cancel();
    if (on) {
      _adCheck = Timer.periodic(const Duration(seconds: 150), (_) => unawaited(_aiBreakCheck()));
    } else {
      _adReturn?.cancel();
      _adOrigin = null;
      _adOriginQueue = null;
      adNote = null;
    }
    notifyListeners();
  }

  void _titleForAds(String? raw, Station c) {
    final k = breakFromTitle(raw, c);
    if (k == BreakKind.music) _titled.add(c.id);
    if (k == BreakKind.ad || (k == BreakKind.talk && _titled.contains(c.id))) onBreak(k);
  }

  /// A break was noticed on the station playing. Public for tests.
  void onBreak(BreakKind k) {
    final c = current;
    if (!adSkip || c == null || !isPlaying || tourActive) return;
    if (k != BreakKind.ad && k != BreakKind.talk) return;
    if (k == BreakKind.talk && isTalkStation(c)) return;
    if (_hopIds.contains(c.id)) return; // already on a stand-in
    final last = _lastHop;
    if (last != null && now().difference(last) < const Duration(seconds: 45)) return;
    unawaited(_hop(c, k));
  }

  Future<void> _hop(Station from, BreakKind k) async {
    _lastHop = now();
    final alts = [for (final x in await similarTo(from)) if (x.station.id != from.id && !failed.contains(x.station.id)) x.station];
    if (alts.isEmpty || current?.id != from.id || _disposed) return;
    if (_adOrigin?.id != from.id) {
      _adOrigin = from;
      _adOriginQueue = List.of(queue);
    }
    final pick = alts.take(5).toList();
    _hopIds = {for (final s in pick) s.id};
    await playFrom(pick, pick.first);
    adNote = '${k == BreakKind.ad ? 'Ad break' : 'Talk'} on ${from.name} · back in ${adHopFor.inMinutes} min';
    _toast('Skipping the ${k == BreakKind.ad ? 'ads' : 'talk'} on ${from.name}');
    _adReturn?.cancel();
    _adReturn = Timer(adHopFor, backFromHop);
    notifyListeners();
  }

  /// Back to the station that had the break (also the "Back now" button).
  void backFromHop() {
    _adReturn?.cancel();
    final o = _adOrigin;
    final q = _adOriginQueue ?? [if (o != null) o];
    _adOrigin = null;
    _adOriginQueue = null;
    adNote = null;
    final c = current;
    // You picked something else meanwhile: stay there.
    if (o == null || c == null || !_hopIds.contains(c.id)) {
      _hopIds = {};
      notifyListeners();
      return;
    }
    _hopIds = {};
    _toast('Back to ${o.name}');
    unawaited(playFrom(q.contains(o) ? q : [o], o));
    notifyListeners();
  }

  /// Stations without song titles: every 2½ minutes Gemini listens to 12 s and says music, ad or talk.
  Future<void> _aiBreakCheck() async {
    final c = current, m = audioModel;
    if (!adSkip || _adChecking || c == null || m == null || !isPlaying) return;
    if (_hopIds.contains(c.id) || song?.source == SongSource.stream) return; // titles do the job
    _adChecking = true;
    try {
      final mem = player.recentAudio(const Duration(seconds: 12), minimum: const Duration(seconds: 6));
      final mime = mem?.mime ?? audioMime(c);
      final smp = sampler;
      if (mime == null || (mem == null && smp == null)) return;
      final bytes = mem?.bytes ?? await smp!.sample(c, seconds: 12);
      if (current?.id != c.id) return;
      onBreak(parseBreakCheck(await m.listen(bytes, mime, breakCheckPrompt)));
    } catch (_) {
      // a missed check is fine
    } finally {
      _adChecking = false;
    }
  }

  // ----- 8. the AI DJ
  /// Speaks the DJ's lines (Gemini's voice, or the phone's). Null in tests that don't need it.
  final DjSpeaker? djVoice;
  DjMode djMode = DjMode.off;
  bool djTalking = false;
  DateTime? _djLast;
  int _djSongs = 0;

  void setDjMode(DjMode m) {
    djMode = m;
    unawaited(store.setString('skyband_dj', m.name));
    if (m == DjMode.off) unawaited(djVoice?.stop());
    notifyListeners();
  }

  bool get _djCan => djMode != DjMode.off && djVoice != null && textModel != null && isPlaying && !casting && !djTalking && current != null;

  /// Every few songs (at most every 6 minutes), when DJ is "always".
  void _djOnSong(Song s, Song? previous) {
    if (djMode != DjMode.always || !_djCan || tourActive) return;
    _djSongs++;
    final last = _djLast;
    if (last != null && (now().difference(last) < const Duration(minutes: 6) || _djSongs < 3)) return;
    unawaited(_djSay(song: s.display, previous: previous?.display));
  }

  /// Each World Tour stop, a few seconds after the station starts.
  void _djOnTourStop(Place p) {
    if (djMode == DjMode.off || djVoice == null || textModel == null) return;
    Timer(const Duration(seconds: 6), () {
      if (!tourActive || place != p || !_djCan) return;
      unawaited(_djSay(song: song?.display, tourCity: '${p.city}${p.country.isEmpty ? '' : ', ${p.country}'}'));
    });
  }

  Future<void> _djSay({String? song, String? previous, String? tourCity}) async {
    final c = current, m = textModel, v = djVoice;
    if (c == null || m == null || v == null) return;
    _djLast = now();
    _djSongs = 0;
    djTalking = true;
    notifyListeners();
    try {
      final t = localTimeAt(place, now());
      final line = cleanDjLine(await m.ask(djSystem, djPrompt(station: c, song: song, previous: previous, localTime: '${t.label} (${t.period})', tourCity: tourCity), maxTokens: 120));
      if (line.isEmpty || current?.id != c.id || !isPlaying) return;
      await _localVolume(0.25); // duck the radio under the voice
      await v.speak(line).timeout(const Duration(seconds: 40), onTimeout: () {});
    } catch (_) {
      // a missed intro is fine
    } finally {
      djTalking = false;
      await _localVolume(1);
      if (!_disposed) notifyListeners();
    }
  }

  // ----- 9. song catcher
  /// Names every song you hear: stations without titles get a quiet "What's this song?" every 3 minutes.
  bool songCatcher = false;
  Timer? _catchTimer;

  void setSongCatcher(bool on) {
    songCatcher = on;
    unawaited(store.setBool('skyband_catcher', on));
    _catchTimer?.cancel();
    if (on) _catchTimer = Timer.periodic(const Duration(minutes: 3), (_) => unawaited(_catchTick()));
    notifyListeners();
  }

  Future<void> _catchTick() async {
    final c = current;
    if (!songCatcher || c == null || !isPlaying || identifying || !canIdentify) return;
    if (song != null && song!.source == SongSource.stream) return; // the station names its songs already
    await identifySong(quiet: true);
  }

  /// Songs heard today (the catcher's count).
  int get caughtToday {
    final t = now();
    final day = DateTime(t.year, t.month, t.day);
    return heard.where((h) => !h.at.isBefore(day)).length;
  }

  // ----- 10. taste profile
  /// One sentence on your taste, and five stations you haven't tried (refreshed weekly).
  String? tasteSummary;
  List<Station> toTry = const [];
  bool tasteBusy = false;

  TasteInput get tasteInput {
    final cutoff = now().subtract(const Duration(days: 60));
    final h = heard.where((x) => x.at.isAfter(cutoff)).toList();
    final played = statsStations.values.toList()..sort((a, b) => b.seconds - a.seconds);
    final known = [...recent, ...stations, ...favorites];
    return TasteInput(
      artists: topOf(h.map((x) => x.artist), 8),
      tags: topOf([...h.expand((x) => musicTags(x.tags)), ...favorites.expand((f) => musicTags(f.tags)), ...recent.expand((r) => musicTags(r.tags))], 8),
      countries: topOf([...h.map((x) => x.country), ...favorites.map((f) => f.country)], 5),
      favourites: [for (final f in favorites.take(10)) f.name],
      mostPlayed: [for (final p in played.take(8)) if (p.seconds >= 300) '${p.name} (${p.seconds ~/ 3600}h ${(p.seconds % 3600) ~/ 60}m)'],
      skippedTags: topOf([for (final s in known) if (skipped.contains(s.id)) ...musicTags(s.tags)], 4),
    );
  }

  void _loadTaste() {
    final j = store.getJson('skyband_taste');
    if (j is! Map) return;
    tasteSummary = j['summary'] is String ? j['summary'] as String : null;
    toTry = [if (j['stations'] is List) for (final x in j['stations'] as List) if (x is Map<String, dynamic>) Station.fromJson(x)];
  }

  /// True when the picks are from an earlier week.
  bool get tasteStale {
    final j = store.getJson('skyband_taste');
    return j is! Map || j['week'] != weekKey(now());
  }

  Future<void> refreshTaste({bool force = false}) async {
    if (tasteBusy || (!force && !tasteStale && toTry.isNotEmpty)) return;
    final input = tasteInput;
    if (input.isEmpty) {
      _toast('Listen to a few stations first, then skyband can learn your taste');
      notifyListeners();
      return;
    }
    tasteBusy = true;
    notifyListeners();
    try {
      TasteResult? r;
      final m = textModel;
      if (m != null) {
        try {
          r = parseTaste(await m.ask(tasteSystem, input.prompt, maxTokens: 400));
        } on AgentException catch (e) {
          _toast('${e.message}. Using your listening counts instead.');
        } catch (_) {}
      }
      r ??= TasteResult(
        input.tags.isEmpty ? '' : 'You mostly play ${input.tags.take(2).join(' and ')}.',
        MoodPlan(tags: input.tags.take(3).toList(), countries: const [], languages: const [], label: '5 to try'),
      );
      final found = r.plan.isEmpty ? <Station>[] : await api.searchMany(r.plan.queries());
      final known = {...favorites.map((f) => f.id), ...recent.map((x) => x.id), ...statsStations.keys};
      toTry = pickFive(rankForMood(r.plan, found, skipped: skipped, failed: failed, limit: 40), known);
      tasteSummary = r.summary.isEmpty ? null : r.summary;
      await store.setJson('skyband_taste', {
        'week': weekKey(now()),
        'summary': tasteSummary,
        'stations': [for (final s in toTry) s.toJson()],
      });
      if (toTry.isEmpty) _toast('Couldn’t find new stations this time');
    } catch (_) {
      _toast('Couldn’t reach the station directory');
    } finally {
      tasteBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  // ---------------------------------------------------------------- Android Auto
  List<Station> _carSearchResults = const [];

  @override
  Station? get carLast => current ?? store.lastStation;

  @override
  Future<List<CarFolder>> carFolders() async => [
        if (favorites.isNotEmpty) const CarFolder('saved', 'Saved'),
        if (recent.isNotEmpty) const CarFolder('recent', 'Recently played'),
        if (canSuggest) const CarFolder('foryou', 'For you'),
        const CarFolder('featured', 'Featured'),
        CarFolder('nearby', 'Around ${place.city}'),
      ];

  @override
  Future<List<Station>> carStations(String folder) async {
    switch (folder) {
      case 'saved':
        return favorites;
      case 'recent':
        return recent;
      case 'foryou':
        await loadSuggestions();
        return [for (final x in suggestions) x.station];
      case 'featured':
        return featured;
      case 'nearby':
        if (stations.isEmpty) await loadStations();
        return visibleStations;
      case 'search':
        return _carSearchResults;
    }
    return const [];
  }

  @override
  Future<void> carPlay(String folder, String stationId) async {
    final list = await carStations(folder);
    final hit = list.where((s) => s.id == stationId).firstOrNull ??
        [...favorites, ...recent, ...featured, ...stations].where((s) => s.id == stationId).firstOrNull;
    if (hit == null) return;
    await playFrom(list.contains(hit) ? list : [hit], hit);
  }

  /// Your own stations first (saved, recent, nearby), then the directory.
  @override
  Future<List<Station>> carSearch(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final mine = [...favorites, ...recent, ...stations, ...featured].where((s) => s.name.toLowerCase().contains(q) || s.tags.toLowerCase().contains(q));
    List<Station> found = const [];
    try {
      found = await api.search(query.trim());
    } catch (_) {}
    final out = <Station>[];
    for (final s in [...mine, ...found]) {
      if (!out.contains(s)) out.add(s);
      if (out.length >= 30) break;
    }
    _carSearchResults = out;
    return out;
  }

  @override
  Future<void> carPlaySearch(String query) async {
    if (query.trim().isEmpty) {
      await handleRemote('play');
      return;
    }
    final list = await carSearch(query);
    if (list.isEmpty) {
      // "Play calm instrumental for a rainy drive": no station is called that, so treat it as a mood.
      if (await askMood(query)) return;
      _toast('No station found for “$query”');
      return;
    }
    await playFrom(list, list.first);
  }

  /// Shazam can identify a song on the radio for free: it hears audio from other apps on Android.
  bool get canShazam => device != null && current != null;

  Future<void> openShazam() async {
    final d = device;
    if (d == null) return;
    switch (await d.openShazam()) {
      case 'opened':
        _toast('Shazam listens through the mic: play skyband on the speaker, not headphones');
      case 'store':
        _toast('Install Shazam, then tap “Shazam it” again');
      default:
        _toast('Couldn’t open Shazam');
    }
    notifyListeners();
  }

  void _startNowPlaying(Station s) {
    _npTimer?.cancel();
    final client = _nowPlaying, src = nowPlayingSource(s);
    if (client == null || src == null) return;
    Future<void> poll() async {
      final text = await client.fetch(src);
      if (_disposed || current != s) return;
      if (text.isEmpty) return; // the stream's own title (if any) stays
      final fed = Song.parse(text, source: SongSource.feed);
      if (fed.display != song?.display) {
        _setSong(fed);
        notifyListeners();
      }
    }

    unawaited(poll());
    _npTimer = Timer.periodic(const Duration(seconds: 30), (_) => poll());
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

  // ---------------------------------------------------------------- add a station
  /// Checks pasted stream links (replaceable in tests).
  StationProber prober = StationProber();

  Future<ProbedStream> probeStation(String link) => prober.probe(link);

  /// Saves a stream you added yourself. With [pinHere] it gets the map's current place, so it shows on the map there.
  Station addCustomStation(ProbedStream p, {String name = '', String genre = '', bool pinHere = true}) {
    final id = 'custom-${p.url.hashCode.toUnsigned(32).toRadixString(16)}';
    final host = Uri.tryParse(p.url)?.host ?? 'My station';
    final n = name.trim().isNotEmpty ? name.trim() : (p.name.isNotEmpty ? p.name : host);
    final st = Station(
      id: id,
      name: n.length > 80 ? n.substring(0, 80) : n,
      url: p.url,
      tags: (genre.trim().isNotEmpty ? genre : p.genre).toLowerCase(),
      codec: p.codec,
      bitrate: p.bitrate,
      homepage: p.homepage,
      country: pinHere ? place.country : '',
      countryCode: pinHere ? place.countryCode : '',
      region: pinHere ? place.city : '',
      lat: pinHere ? place.lat : null,
      lng: pinHere ? place.lng : null,
    );
    favorites = [st, ...favorites.where((f) => f.id != id)];
    unawaited(store.setFavorites(favorites));
    if (pinHere && !stations.contains(st) && activeMood == null) stations = [st, ...stations];
    _toast('Added “${st.name}” to Saved');
    notifyListeners();
    return st;
  }

  // ---------------------------------------------------------------- rewind live radio
  /// Keep the last 15 minutes of MP3/AAC stations in memory so they can be rewound.
  bool rewindOn = true;

  void setRewindOn(bool v) {
    rewindOn = v;
    player.rewindEnabled = v;
    unawaited(store.setBool('skyband_rewind', v));
    notifyListeners();
  }

  RewindInfo? get rewind => player.rewind;

  Future<void> rewindBy(Duration d) async {
    final r = player.rewind;
    if (r == null) return;
    await player.seekBehindLive(r.behind + d);
    notifyListeners();
  }

  Future<void> forwardBy(Duration d) async {
    final r = player.rewind;
    if (r == null) return;
    await player.seekBehindLive(r.behind - d);
    notifyListeners();
  }

  Future<void> goLive() async {
    if (player.rewind == null) return;
    await player.seekBehindLive(Duration.zero);
    notifyListeners();
  }

  /// Sleep timer: the last [sleepFade] fades the sound out, then it pauses (and puts the volume back).
  static const sleepFade = Duration(seconds: 30);

  /// True when the timer is "after this song" rather than a set time.
  bool sleepAfterSong = false;
  Timer? _fadeTimer;
  int _fadeStep = 0;

  void setSleepTimer(Duration? d) {
    _cancelSleep();
    if (d == null) {
      _toast('Sleep timer off');
    } else {
      sleepAt = now().add(d);
      final fadeIn = d - sleepFade;
      if (fadeIn > Duration.zero) {
        _sleepTimer = Timer(fadeIn, _startFade);
      } else {
        _startFade(over: d);
      }
      _toast('Sleeping in ${d.inMinutes < 1 ? 1 : d.inMinutes} min, fading out at the end');
    }
    notifyListeners();
  }

  /// Fades out and pauses when the song on the air changes (needs a station that sends song titles).
  void setSleepAfterSong() {
    _cancelSleep();
    if (song == null) {
      _toast('This station doesn’t say what’s playing, so pick a time instead');
    } else {
      sleepAfterSong = true;
      _toast('Sleeping after “${song!.display}”');
    }
    notifyListeners();
  }

  void _cancelSleep() {
    final fading = _fadeTimer != null;
    _sleepTimer?.cancel();
    _fadeTimer?.cancel();
    _sleepTimer = null;
    _fadeTimer = null;
    sleepAt = null;
    sleepAfterSong = false;
    if (fading) unawaited(_localVolume(1));
  }

  void _startFade({Duration over = sleepFade}) {
    _sleepTimer?.cancel();
    _fadeTimer?.cancel();
    final steps = (over.inMilliseconds / 1000).ceil().clamp(1, 60);
    _fadeStep = 0;
    _fadeTimer = Timer.periodic(Duration(milliseconds: over.inMilliseconds ~/ steps), (t) {
      _fadeStep++;
      final v = 1 - _fadeStep / steps;
      unawaited(_localVolume(v < 0 ? 0 : v));
      for (final l in AmbientLayer.values) {
        if ((ambientLevels[l] ?? 0) > 0) unawaited(ambient?.setLevel(l, (ambientLevels[l] ?? 0) * (v < 0 ? 0 : v)));
      }
      if (_fadeStep >= steps) {
        t.cancel();
        _fadeTimer = null;
        _sleepDone();
      }
    });
  }

  void _sleepDone() {
    sleepAt = null;
    sleepAfterSong = false;
    unawaited(player.pause().then((_) => _localVolume(1)));
    unawaited(ambient?.stopAll());
    for (final l in AmbientLayer.values) {
      ambientLevels[l] = 0;
    }
    _toast('Sleep timer: paused');
    if (!_disposed) notifyListeners();
  }

  void clearRecent() {
    recent = const [];
    unawaited(store.setRecent(recent));
    notifyListeners();
  }

  // ---------------------------------------------------------------- passport
  void _loadPassport() {
    final raw = store.getJson('skyband_passport');
    passport = raw is List
        ? raw
            .whereType<Map>()
            .map((m) => PassportStamp('${m['country'] ?? ''}', '${m['countryCode'] ?? ''}'))
            .where((p) => p.country.isNotEmpty)
            .toList()
        : const [];
  }

  void _stamp(Station s) {
    final c = s.country.trim();
    if (c.isEmpty || c == 'Global') return;
    if (passport.any((p) => p.country.toLowerCase() == c.toLowerCase())) return;
    passport = [PassportStamp(c, s.countryCode), ...passport];
    unawaited(store.setJson('skyband_passport', passport.map((p) => p.toJson()).toList()));
    _toast('New stamp: $c');
  }

  // ---------------------------------------------------------------- listening stats (on this phone only)
  static const statsTick = Duration(seconds: 10);

  static String dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _loadStats() {
    final s = store.getJson('skyband_stats');
    if (s is! Map) return;
    statsTotal = (s['total'] is num) ? (s['total'] as num).toInt() : 0;
    Map<String, int> ints(Object? m) =>
        m is Map ? {for (final e in m.entries) '${e.key}': (e.value is num ? (e.value as num).toInt() : 0)} : {};
    statsDays = ints(s['days']);
    statsCountries = ints(s['countries']);
    final st = s['stations'];
    statsStations = st is Map
        ? {
            for (final e in st.entries)
              if (e.value is Map) '${e.key}': StationStat('${(e.value as Map)['name'] ?? ''}', ((e.value as Map)['sec'] as num?)?.toInt() ?? 0)
          }
        : {};
  }

  void _startStats() {
    _statsTimer ??= Timer.periodic(statsTick, (_) => recordListening(statsTick.inSeconds));
  }

  void recordListening(int sec) {
    final s = current;
    if (s == null) return;
    statsTotal += sec;
    final k = dayKey(now());
    statsDays[k] = (statsDays[k] ?? 0) + sec;
    final prev = statsStations[s.id];
    statsStations[s.id] = StationStat(s.name.length > 80 ? s.name.substring(0, 80) : s.name, (prev?.seconds ?? 0) + sec);
    if (s.country.isNotEmpty) statsCountries[s.country] = (statsCountries[s.country] ?? 0) + sec;
    final days = statsDays.keys.toList()..sort();
    for (final d in days.take(max(0, days.length - 60))) {
      statsDays.remove(d);
    }
    if (statsStations.length > 50) {
      final top = statsStations.entries.toList()..sort((a, b) => b.value.seconds - a.value.seconds);
      statsStations = Map.fromEntries(top.take(50));
    }
    // Saved once a minute (and on pause), not every tick: each save rewrites the whole settings file.
    _unsavedStats += sec;
    if (_unsavedStats >= 60) _saveStats();
    notifyListeners();
  }

  int _unsavedStats = 0;

  void _saveStats() {
    if (_unsavedStats == 0) return;
    _unsavedStats = 0;
    unawaited(store.setJson('skyband_stats', {
      'total': statsTotal,
      'days': statsDays,
      'countries': statsCountries,
      'stations': {for (final e in statsStations.entries) e.key: {'name': e.value.name, 'sec': e.value.seconds}},
    }));
  }

  int get listenedToday => statsDays[dayKey(now())] ?? 0;

  int get listenedWeek {
    var t = 0;
    for (var i = 0; i < 7; i++) {
      t += statsDays[dayKey(now().subtract(Duration(days: i)))] ?? 0;
    }
    return t;
  }

  List<StationStat> get topStations => (statsStations.values.toList()..sort((a, b) => b.seconds - a.seconds)).take(3).toList();

  static String formatListen(int sec) {
    final m = sec ~/ 60;
    if (m < 1) return sec > 0 ? '<1m' : '0m';
    return m >= 60 ? '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m' : '${m}m';
  }

  // ---------------------------------------------------------------- wake-up alarm
  static const alarmGrace = Duration(minutes: 15);

  /// Next time the clock shows [hour]:[minute] (today if still ahead, else tomorrow).
  DateTime nextAlarmTime(int hour, int minute) {
    final n = now();
    var d = DateTime(n.year, n.month, n.day, hour, minute);
    if (!d.isAfter(n)) d = d.add(const Duration(days: 1));
    return d;
  }

  void setAlarm(int hour, int minute) {
    final at = nextAlarmTime(hour, minute);
    _armAlarm(at);
    final mins = at.difference(now()).inMinutes;
    _toast('Alarm set: rings in ${mins ~/ 60}h ${(mins % 60).toString().padLeft(2, '0')}m');
    notifyListeners();
  }

  void cancelAlarm() {
    _armAlarm(null);
    _toast('Alarm off');
    notifyListeners();
  }

  void _armAlarm(DateTime? at) {
    alarmAt = at;
    unawaited(store.setInt('skyband_alarm', at?.millisecondsSinceEpoch));
    _alarmTimer?.cancel();
    _alarmTimer = at == null ? null : Timer.periodic(const Duration(seconds: 10), (_) => alarmTick());
  }

  void alarmTick() {
    final at = alarmAt;
    if (at == null) return;
    final n = now();
    if (n.isBefore(at)) return;
    final late = n.difference(at) > alarmGrace;
    _armAlarm(null);
    if (late) {
      _toast('Your wake-up alarm was missed while the phone was asleep');
    } else {
      _toast('Good morning! Wake-up alarm');
      if (!isPlaying) {
        final s = current ?? (visibleStations.isNotEmpty ? visibleStations.first : featuredStations.first);
        unawaited(playFrom(queue.contains(s) ? queue : [s], s));
      }
    }
    if (!_disposed) notifyListeners();
  }

  // ---------------------------------------------------------------- ambient mixer
  void setAmbient(AmbientLayer l, double v) {
    ambientLevels[l] = v;
    unawaited(ambient?.setLevel(l, v));
    notifyListeners();
  }

  bool get ambientOn => ambientLevels.values.any((v) => v > 0.001);

  // ---------------------------------------------------------------- encrypted backup
  DateTime? get lastBackup {
    final ms = store.getInt('skyband_last_backup');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  void markBackedUp() {
    unawaited(store.setInt('skyband_last_backup', now().millisecondsSinceEpoch));
    notifyListeners();
  }

  // ---------------------------------------------------------------- automatic backup
  /// The file automatic backups keep up to date in the chosen folder.
  static const autoBackupFile = 'skyband-backup.skyband';

  /// Dated copies kept beside it (one per day, newest [autoBackupCopies]).
  static const autoBackupCopies = 3;
  static final _datedCopy = RegExp(r'^skyband-auto-\d{4}-\d{2}-\d{2}\.skyband$');

  /// How long after a change the backup is written, and the least time between two writes.
  static const autoBackupDelay = Duration(minutes: 1);
  static const autoBackupMinGap = Duration(minutes: 10);

  static const _kAutoFolder = 'skyband_auto_backup_folder';
  static const _kAutoFolderName = 'skyband_auto_backup_folder_name';
  static const _kAutoAt = 'skyband_auto_backup_at';
  static const _kAutoHash = 'skyband_auto_backup_hash';
  static const _kAutoDay = 'skyband_auto_backup_day';
  static const _kAutoProblem = 'skyband_auto_backup_problem';
  static const _autoSecret = 'auto_backup_key';

  Timer? _autoTimer;
  DateTime? _lastAutoWrite;

  /// True while an automatic backup is being written.
  bool autoBackupBusy = false;

  String? get autoBackupFolder => store.getString(_kAutoFolder);
  String? get autoBackupFolderName => store.getString(_kAutoFolderName);
  bool get autoBackupOn => autoBackupFolder != null;

  /// When the automatic backup was last written.
  DateTime? get autoBackupAt {
    final ms = store.getInt(_kAutoAt);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Why the last automatic backup failed (cleared by the next good one).
  String? get autoBackupProblem => store.getString(_kAutoProblem);

  static String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// FNV-1a over the backed-up settings, to tell whether anything changed since the last write.
  static String _fingerprint(Object? prefs) {
    var h = 0x811c9dc5;
    for (final b in utf8.encode(jsonEncode(prefs))) {
      h = ((h ^ b) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16);
  }

  /// Turns automatic backups on: picks a folder, stretches [passphrase] once and keeps only the resulting key
  /// (sealed by the phone's Keystore), then writes the first backup. False when the folder picker was cancelled.
  Future<bool> enableAutoBackup(String passphrase) async {
    final d = device;
    if (d == null) throw const BackupException('Automatic backups aren’t available on this device');
    final picked = await d.pickBackupFolder();
    if (picked == null) return false;
    final key = await backupCodec.deriveKey(passphrase);
    final old = autoBackupFolder;
    if (old != null && old != picked.uri) await d.releaseFolder(old);
    await d.putSecret(_autoSecret, key.toJson());
    await store.setString(_kAutoFolder, picked.uri);
    await store.setString(_kAutoFolderName, picked.name);
    for (final k in [_kAutoHash, _kAutoDay, _kAutoProblem]) {
      await store.remove(k);
    }
    await runAutoBackup(force: true);
    return true;
  }

  /// Moves automatic backups to another folder (same passphrase). False when cancelled.
  Future<bool> changeAutoBackupFolder() async {
    final d = device;
    final old = autoBackupFolder;
    if (d == null || old == null) return false;
    final picked = await d.pickBackupFolder();
    if (picked == null) return false;
    if (picked.uri != old) await d.releaseFolder(old);
    await store.setString(_kAutoFolder, picked.uri);
    await store.setString(_kAutoFolderName, picked.name);
    await store.remove(_kAutoProblem);
    await runAutoBackup(force: true);
    return true;
  }

  /// Turns automatic backups off. The files already in the folder stay there.
  Future<void> disableAutoBackup() async {
    _autoTimer?.cancel();
    _autoTimer = null;
    final d = device;
    final folder = autoBackupFolder;
    if (d != null) {
      if (folder != null) await d.releaseFolder(folder);
      await d.putSecret(_autoSecret, null);
    }
    for (final k in [_kAutoFolder, _kAutoFolderName, _kAutoAt, _kAutoHash, _kAutoDay, _kAutoProblem]) {
      await store.remove(k);
    }
    notifyListeners();
  }

  /// Writes the backup file (and today's dated copy) when something changed or a day has passed, or always
  /// with [force]. True when a file was written.
  Future<bool> runAutoBackup({bool force = false}) async {
    _autoTimer?.cancel();
    _autoTimer = null;
    final d = device;
    final folder = autoBackupFolder;
    if (d == null || folder == null || autoBackupBusy || _disposed) return false;
    final data = buildBackup();
    final hash = _fingerprint(data['prefs']);
    final today = _day(now());
    if (!force && autoBackupProblem == null && store.getString(_kAutoHash) == hash && store.getString(_kAutoDay) == today) return false;
    autoBackupBusy = true;
    try {
      final key = BackupKey.fromJson(await d.getSecret(_autoSecret));
      if (key == null) throw const BackupException('Set your passphrase again to keep backing up');
      if (!await d.folderAvailable(folder)) {
        throw BackupException('Can’t reach ${autoBackupFolderName ?? 'the backup folder'} any more. Pick the folder again.');
      }
      final bytes = await backupCodec.encryptWithKey(data, key);
      await d.writeToFolder(folder, autoBackupFile, bytes);
      await d.writeToFolder(folder, 'skyband-auto-$today.skyband', bytes);
      final dated = (await d.listFolder(folder)).where(_datedCopy.hasMatch).toList()..sort();
      for (final old in dated.reversed.skip(autoBackupCopies)) {
        await d.deleteFromFolder(folder, old);
      }
      final t = now();
      _lastAutoWrite = t;
      await store.setString(_kAutoHash, hash);
      await store.setString(_kAutoDay, today);
      await store.setInt(_kAutoAt, t.millisecondsSinceEpoch);
      await store.setInt('skyband_last_backup', t.millisecondsSinceEpoch);
      await store.remove(_kAutoProblem);
      return true;
    } catch (e) {
      final why = e is BackupException ? e.message : 'Couldn’t write the backup: $e';
      await store.setString(_kAutoProblem, why);
      _lastAutoWrite = now(); // wait the usual gap before trying again
      return false;
    } finally {
      autoBackupBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Every change notifies listeners; with automatic backups on, that schedules a check a minute later
  /// (at most one write every [autoBackupMinGap]). Unchanged data writes nothing.
  void _autoBackupPoke() {
    if (_disposed || _autoTimer != null || autoBackupBusy || device == null || !autoBackupOn) return;
    var wait = autoBackupDelay;
    final last = _lastAutoWrite;
    if (last != null) {
      final gap = autoBackupMinGap - now().difference(last);
      if (gap > wait) wait = gap;
    }
    _autoTimer = Timer(wait, () {
      _autoTimer = null;
      unawaited(runAutoBackup());
    });
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
    _autoBackupPoke();
  }

  /// Everything worth keeping, in a form [restoreBackup] reads back. Encrypted by the caller.
  Map<String, Object?> buildBackup() => {
        'format': 'skyband-backup',
        'version': 1,
        'app': 'android',
        'created': now().toUtc().toIso8601String(),
        'prefs': store.dump(),
      };

  static Map<String, Object?> _prefsOf(Map<String, Object?> backup) {
    if (backup['format'] != 'skyband-backup') throw const FormatException('Not a skyband backup');
    final p = backup['prefs'];
    return p is Map<String, Object?> ? p : const {};
  }

  BackupPreview previewBackup(Map<String, Object?> backup) {
    final p = _prefsOf(backup);
    final passport = Store.untyped(p['skyband_passport']);
    final stats = Store.untyped(p['skyband_stats']);
    int stamps = 0, total = 0;
    try {
      final l = passport is String ? jsonDecode(passport) : null;
      if (l is List) stamps = l.length;
      final m = stats is String ? jsonDecode(stats) : null;
      if (m is Map && m['total'] is num) total = (m['total'] as num).toInt();
    } catch (_) {}
    return BackupPreview(
      saved: Store.parseStations(Store.untyped(p['skyband_favorites'])).length,
      stamps: stamps,
      created: DateTime.tryParse('${backup['created'] ?? ''}')?.toLocal(),
      listenedSeconds: total,
    );
  }

  /// Restores a decrypted backup. Saved stations, the log and passport stamps are merged with what's
  /// already here (nothing is lost); listening stats keep whichever has more time; settings are replaced.
  Future<RestoreSummary> restoreBackup(Map<String, Object?> backup) async {
    final p = _prefsOf(backup);
    const merged = {'skyband_favorites', 'skyband_recent', 'skyband_passport', 'skyband_stats'};
    var settings = 0;
    for (final e in p.entries) {
      if (merged.contains(e.key)) continue;
      final v = Store.untyped(e.value);
      if (v == null || !e.key.startsWith('skyband_') || Store.isDeviceOnly(e.key)) continue;
      await store.putRaw(e.key, v);
      settings++;
    }

    final inFav = Store.parseStations(Store.untyped(p['skyband_favorites']));
    final fav = [...favorites, ...inFav.where((s) => !favorites.contains(s))];
    final savedAdded = fav.length - favorites.length;
    await store.setFavorites(fav);

    final inRecent = Store.parseStations(Store.untyped(p['skyband_recent']));
    await store.setRecent([...recent, ...inRecent.where((s) => !recent.contains(s))]);

    var stampsAdded = 0;
    try {
      final raw = Store.untyped(p['skyband_passport']);
      final l = raw is String ? jsonDecode(raw) : null;
      if (l is List) {
        final have = passport.map((s) => s.country.toLowerCase()).toSet();
        final add = [
          for (final m in l.whereType<Map>())
            if ('${m['country'] ?? ''}'.isNotEmpty && have.add('${m['country']}'.toLowerCase()))
              PassportStamp('${m['country']}', '${m['countryCode'] ?? ''}'),
        ];
        stampsAdded = add.length;
        await store.setJson('skyband_passport', [...passport, ...add].map((s) => s.toJson()).toList());
      }
      final st = Store.untyped(p['skyband_stats']);
      final m = st is String ? jsonDecode(st) : null;
      if (m is Map && m['total'] is num && (m['total'] as num).toInt() > statsTotal) await store.setString('skyband_stats', st as String);
    } catch (_) {/* a damaged section is skipped, the rest still restores */}

    final from = place;
    _loadSaved();
    current ??= store.lastStation;
    activeMood = null;
    _toast('Restored from backup');
    notifyListeners();
    if (from.lat != place.lat || from.lng != place.lng) unawaited(loadStations());
    return RestoreSummary(savedAdded: savedAdded, stampsAdded: stampsAdded, settings: settings);
  }

  // ---------------------------------------------------------------- share + toasts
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
    // The stream itself, so the link plays for stations the directory doesn't know (ones you added) and in the app.
    if (st != null && st.url.startsWith('http')) p['s'] = st.url;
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
    _captionSeq++;
    for (final t in [_stallTimer, _sleepTimer, _tourTimer, _statsTimer, _npTimer, _alarmTimer, _watchdog, _autoTimer, _adCheck, _adReturn, _fadeTimer, _catchTimer]) {
      t?.cancel();
    }
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
