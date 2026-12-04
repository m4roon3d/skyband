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

  /// Radio Browser search with mirror failover. HTTPS streams only, broken stations hidden.
  Future<List<Map<String, dynamic>>> rawSearch(Map<String, String> params) async {
    final q = {'is_https': 'true', 'hidebroken': 'true', 'order': 'clickcount', 'reverse': 'true', 'limit': '120', ...params};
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

  static List<Station> toStations(Iterable<Map<String, dynamic>> raw) {
    final seenIds = <String>{}, seenUrls = <String>{};
    final out = <Station>[];
    for (final r in raw) {
      final s = Station.fromRadioBrowser(r);
      if (!s.url.startsWith('https://')) continue;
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
    final queries = <Map<String, String>>[];
    switch (scope) {
      case Scope.nearby:
        queries.add({'geo_lat': '${place.lat}', 'geo_long': '${place.lng}', 'geo_distance': '150000', 'limit': '150'});
        if (cc.isNotEmpty) queries.add({'countrycode': cc, 'name': place.city});
        if (cc.isNotEmpty && place.region.isNotEmpty) queries.add({'countrycode': cc, 'state': place.region, 'limit': '60'});
      case Scope.city:
        if (cc.isNotEmpty) {
          queries.add({'countrycode': cc, 'name': place.city});
          queries.add({'countrycode': cc, 'tag': place.city.toLowerCase(), 'limit': '60'});
          queries.add({'countrycode': cc, 'state': place.city, 'limit': '60'});
        }
        queries.add({'geo_lat': '${place.lat}', 'geo_long': '${place.lng}', 'geo_distance': '40000', 'limit': '100'});
      case Scope.region:
        if (cc.isNotEmpty && place.region.isNotEmpty) queries.add({'countrycode': cc, 'state': place.region});
        if (cc.isNotEmpty) queries.add({'countrycode': cc, 'name': place.city});
        if (queries.isEmpty) queries.add({'geo_lat': '${place.lat}', 'geo_long': '${place.lng}', 'geo_distance': '400000'});
      case Scope.country:
        queries.add(cc.isNotEmpty ? {'countrycode': cc, 'limit': '200'} : {'geo_lat': '${place.lat}', 'geo_long': '${place.lng}', 'geo_distance': '800000'});
      case Scope.world:
        queries.add({'limit': '200'});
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
