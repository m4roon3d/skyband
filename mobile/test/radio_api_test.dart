import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skyband/data/catalogue.dart';
import 'package:skyband/models/place.dart';
import 'package:skyband/services/radio_api.dart';

void main() {
  late List<Uri> calls;
  RadioBrowserApi api() {
    calls = [];
    return RadioBrowserApi(
      client: MockClient((req) async {
        calls.add(req.url);
        final q = req.url.queryParameters;
        // Simulated directory: Virgin Radio Dubai has a state but no coordinates; AIR Rainbow says "Bangalore".
        final rows = <Map<String, Object?>>[
          if (q['state'] == 'Dubai') {'stationuuid': 'vr', 'name': 'Virgin Radio Dubai 104.4 FM', 'url_resolved': 'https://radio.virginradio.co.uk/stream', 'countrycode': 'AE', 'state': 'Dubai'},
          if (q['name']?.toLowerCase() == 'bangalore') {'stationuuid': 'rb', 'name': 'Air FM Rainbow Bangalore', 'url_resolved': 'https://air.example/playlist.m3u8', 'countrycode': 'IN'},
          if (q['countrycode'] == 'IT' && q['name'] == null && q['state'] == null && q['tag'] == null)
            {'stationuuid': 'kk', 'name': 'Radio Kiss Kiss', 'url_resolved': 'http://wma08.fluidstream.net:4610/', 'countrycode': 'IT'},
        ];
        return http.Response(jsonEncode(rows), 200, headers: {'content-type': 'application/json'});
      }),
    );
  }

  Place city(String name) => anchorPlaces.firstWhere((p) => p.city == name);

  test('no query is limited to https streams', () async {
    await api().stationsFor(city('Bengaluru'), Scope.nearby);
    expect(calls, isNotEmpty);
    for (final c in calls) {
      expect(c.queryParameters.containsKey('is_https'), isFalse, reason: '$c');
      expect(c.queryParameters['hidebroken'], 'true');
    }
  });

  test('Bengaluru also searches "Bangalore" (Air FM Rainbow Bangalore has no coordinates)', () async {
    final out = await api().stationsFor(city('Bengaluru'), Scope.nearby);
    expect(out.map((s) => s.name), contains('Air FM Rainbow Bangalore'));
    expect(calls.any((c) => c.queryParameters['name']?.toLowerCase() == 'bangalore'), isTrue);
  });

  test('City scope matches the recorded state too (Virgin Radio Dubai)', () async {
    final out = await api().stationsFor(const Place(city: 'Dubai', country: 'United Arab Emirates', countryCode: 'AE', lat: 25.2, lng: 55.27), Scope.city);
    expect(out.map((s) => s.name), contains('Virgin Radio Dubai 104.4 FM'));
  });

  test('country scope asks for 500 and keeps http stations (Radio Kiss Kiss)', () async {
    final out = await api().stationsFor(const Place(city: 'Rome', country: 'Italy', countryCode: 'IT', lat: 41.9, lng: 12.5), Scope.country);
    expect(calls.single.queryParameters['limit'], '500');
    expect(out.single.name, 'Radio Kiss Kiss');
  });

  test('nearby caps are raised to 300', () async {
    await api().stationsFor(city('London'), Scope.nearby);
    final geo = calls.firstWhere((c) => c.queryParameters.containsKey('geo_lat'));
    expect(geo.queryParameters['limit'], '300');
  });

  test('city aliases', () {
    expect(RadioBrowserApi.cityNames('Bengaluru'), ['Bengaluru', 'bangalore']);
    expect(RadioBrowserApi.cityNames('Rome'), ['Rome', 'roma']);
    expect(RadioBrowserApi.cityNames('Tokyo'), ['Tokyo']);
  });
}
