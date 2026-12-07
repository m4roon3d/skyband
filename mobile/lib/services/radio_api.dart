import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/place.dart';
import '../models/station.dart';

/// Everything the app needs from the network. An interface so tests can run offline.
abstract class RadioApi {
  Future<List<Station>> stationsFor(Place place, Scope scope);
  Future<List<Station>> search(String query);
  Future<List<Station>> airStations();
  Future<List<Station>> byTag(String tag);

  /// Several directory searches at once (for "For you"); results combined, failures skipped.
  Future<List<Station>> searchMany(List<Map<String, String>> queries);
  Future<Place?> reverseGeocode(double lat, double lng);
  Future<Place?> geocode(String query);
}

class RadioBrowserApi implements RadioApi {
  RadioBrowserApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const mirrors = [
    'https://de1.api.radio-browser.info',
    'https://nl1.api.radio-browser.info',
    'https://at1.api.radio-browser.info',
  ];
  static const userAgent = 'skyband-android/1.0 (+https://github.com/m4roon3d/skyband)';

  /// Radio Browser search with mirror failover; broken stations hidden. Plain-http streams are included:
  /// Android can play them (about 40% of most countries' stations, e.g. Radio Kiss Kiss, 98.8 Kiss FM).
  Future<List<Map<String, dynamic>>> rawSearch(Map<String, String> params) async {
    final q = {'hidebroken': 'true', 'order': 'clickcount', 'reverse': 'true', 'limit': '120', ...params};
    Object? lastError;
    for (final base in mirrors) {
      try {
        final uri = Uri.parse('$base/json/stations/search').replace(queryParameters: q);
        final res = await _client.get(uri, headers: {'User-Agent': userAgent}).timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) continue;
        final data = jsonDecode(utf8.decode(res.bodyBytes));
        if (data is List) return data.whereType<Map<String, dynamic>>().toList();
      } catch (e) {
        lastError = e;
      }
    }
    throw StateError('Radio Browser unreachable${lastError == null ? '' : ': $lastError'}');
  }

  /// http(s) streams the phone can play directly; playlist files (.pls/.m3u/.asx) are not.
  static bool isPlayableUrl(String url) {
    final u = url.toLowerCase();
    if (!u.startsWith('https://') && !u.startsWith('http://')) return false;
    return !RegExp(r'\.(pls|m3u|asx|xspf)(\?|$)').hasMatch(u);
  }

  /// Other names a city goes by in station names and tags (same list as the web app).
  static const cityAliases = <String, List<String>>{
    'bengaluru': ['bangalore'], 'bangalore': ['bengaluru'], 'mumbai': ['bombay'], 'kolkata': ['calcutta'],
    'chennai': ['madras'], 'new delhi': ['delhi'], 'delhi': ['new delhi'], 'rome': ['roma'], 'roma': ['rome'],
    'milan': ['milano'], 'florence': ['firenze'], 'munich': ['münchen'], 'cologne': ['köln'], 'vienna': ['wien'],
    'prague': ['praha'], 'warsaw': ['warszawa'], 'brussels': ['bruxelles'], 'copenhagen': ['københavn'],
    'zurich': ['zürich'], 'geneva': ['genève'], 'athens': ['athina'], 'lisbon': ['lisboa'], 'moscow': ['moskva'],
    'kyiv': ['kiev'], 'new york': ['nyc'], 'johannesburg': ['joburg'], 'bangkok': ['krung thep'],
  };

  static List<String> cityNames(String city) {
    final c = city.trim();
    if (c.isEmpty) return const [];
    return [c, ...?cityAliases[c.toLowerCase()]];
  }

  static List<Station> toStations(Iterable<Map<String, dynamic>> raw) {
    final seenIds = <String>{}, seenUrls = <String>{};
    final out = <Station>[];
    for (final r in raw) {
      final s = Station.fromRadioBrowser(r);
      if (!isPlayableUrl(s.url)) continue;
      if (!seenIds.add(s.id) || !seenUrls.add(s.url)) continue;
      out.add(s);
    }
    return out;
  }

  /// Runs several searches in parallel and tolerates individual failures; throws only if all fail.
  Future<List<Map<String, dynamic>>> _fanOut(List<Map<String, String>> queries) async {
    final results = await Future.wait(queries.map((q) => rawSearch(q).then<List<Map<String, dynamic>>?>((v) => v, onError: (_) => null)));
    final ok = results.whereType<List<Map<String, dynamic>>>().toList();
    if (ok.isEmpty) throw StateError('Radio Browser unreachable');
    return ok.expand((e) => e).toList();
  }

  @override
  Future<List<Station>> stationsFor(Place place, Scope scope) async {
    final cc = place.countryCode.toUpperCase();
    final names = cityNames(place.city);
    final queries = <Map<String, String>>[];
    // Most stations have no coordinates (in the UK only ~1 in 5 do), so every local scope also matches
    // the city's names and the station's recorded state/region, not just distance.
    void byCity({String limit = '150'}) {
      if (cc.isEmpty) return;
      for (final n in names) {
        queries.add({'countrycode': cc, 'name': n, 'limit': limit});
        queries.add({'countrycode': cc, 'state': n, 'limit': limit});
        queries.add({'countrycode': cc, 'tag': n.toLowerCase(), 'limit': '80'});
      }
    }

    switch (scope) {
      case Scope.nearby:
        queries.add({'geo_lat': '${place.lat}', 'geo_long': '${place.lng}', 'geo_distance': '150000', 'limit': '300'});
        byCity();
        if (cc.isNotEmpty && place.region.isNotEmpty) queries.add({'countrycode': cc, 'state': place.region, 'limit': '150'});
      case Scope.city:
        byCity(limit: '300');
        queries.add({'geo_lat': '${place.lat}', 'geo_long': '${place.lng}', 'geo_distance': '40000', 'limit': '200'});
      case Scope.region:
        if (cc.isNotEmpty && place.region.isNotEmpty) queries.add({'countrycode': cc, 'state': place.region, 'limit': '300'});
        byCity();
        if (cc.isEmpty || place.region.isEmpty) queries.add({'geo_lat': '${place.lat}', 'geo_long': '${place.lng}', 'geo_distance': '400000', 'limit': '300'});
      case Scope.country:
        queries.add(cc.isNotEmpty ? {'countrycode': cc, 'limit': '500'} : {'geo_lat': '${place.lat}', 'geo_long': '${place.lng}', 'geo_distance': '800000', 'limit': '500'});
      case Scope.world:
        queries.add({'limit': '300'});
    }
    return toStations(await _fanOut(queries));
  }

  @override
  Future<List<Station>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    return toStations(await _fanOut([
      {'name': q, 'limit': '100'},
      {'tag': q.toLowerCase(), 'limit': '60'},
    ]));
  }

  @override
  Future<List<Station>> airStations() async {
    final raw = await _fanOut([for (final n in airQueries) {'countrycode': 'IN', 'name': n, 'limit': '100'}]);
    return toStations(raw.where(isAirStation));
  }

  @override
  Future<List<Station>> searchMany(List<Map<String, String>> queries) async => toStations(await _fanOut(queries));

  @override
  Future<List<Station>> byTag(String tag) async => toStations(await _fanOut([
        {'tag': tag, 'limit': '150'},
      ]));

  @override
  Future<Place?> reverseGeocode(double lat, double lng) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse',
          {'format': 'jsonv2', 'lat': '$lat', 'lon': '$lng', 'zoom': '10', 'accept-language': 'en'});
      final res = await _client.get(uri, headers: {'User-Agent': userAgent}).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      return placeFromNominatim(j, lat, lng);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Place?> geocode(String query) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search',
          {'format': 'jsonv2', 'q': query, 'limit': '1', 'addressdetails': '1', 'accept-language': 'en'});
      final res = await _client.get(uri, headers: {'User-Agent': userAgent}).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is! List || j.isEmpty || j.first is! Map) return null;
      final hit = j.first as Map;
      final lat = double.tryParse('${hit['lat']}'), lng = double.tryParse('${hit['lon']}');
      if (lat == null || lng == null) return null;
      return placeFromNominatim(hit, lat, lng);
    } catch (_) {
      return null;
    }
  }

  static Place? placeFromNominatim(Object? j, double lat, double lng) {
    if (j is! Map) return null;
    final a = j['address'];
    if (a is! Map) return null;
    String pick(List<String> keys) {
      for (final k in keys) {
        final v = a[k];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
      return '';
    }

    final city = pick(['city', 'town', 'village', 'municipality', 'county', 'state_district', 'state', 'country']);
    return Place(
      city: city.isEmpty ? 'Somewhere' : city,
      region: pick(['state', 'region', 'province']),
      country: pick(['country']),
      countryCode: pick(['country_code']).toUpperCase(),
      lat: lat,
      lng: lng,
    );
  }
}
