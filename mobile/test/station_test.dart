import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/data/catalogue.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/radio_api.dart';

void main() {
  group('Station.fromRadioBrowser', () {
    test('normalises a Radio Browser record', () {
      final s = Station.fromRadioBrowser({
        'stationuuid': 'u1',
        'name': '  Radio City 91.1 FM ',
        'url': 'https://x/y',
        'url_resolved': 'https://cdn.example.com/live.m3u8',
        'countrycode': 'in',
        'country': 'India',
        'state': 'Karnataka',
        'codec': 'aac',
        'bitrate': '64',
        'geo_lat': '12.9',
        'geo_long': 77.5,
        'lastcheckok': 1,
        'clickcount': 300,
      });
      expect(s.id, 'u1');
      expect(s.name, 'Radio City 91.1 FM');
      expect(s.url, 'https://cdn.example.com/live.m3u8');
      expect(s.countryCode, 'IN');
      expect(s.isHls, isTrue);
      expect(s.quality, 'HLS · 64k');
      expect(s.place, 'Karnataka, India');
      expect(s.hasGeo, isTrue);
      expect(s.band, Band.fm);
      expect(s.reliability, inInclusiveRange(15, 98));
    });

    test('round-trips through toJson', () {
      final s = featuredStations.first;
      final back = Station.fromJson(s.toJson());
      expect(back, s);
      expect(back.url, s.url);
      expect(back.lat, s.lat);
    });

    test('missing geo and zero geo are treated as no geo', () {
      expect(Station.fromRadioBrowser({'stationuuid': 'x', 'url': 'https://a'}).hasGeo, isFalse);
      expect(Station.fromRadioBrowser({'stationuuid': 'x', 'url': 'https://a', 'geo_lat': 0, 'geo_long': 0}).hasGeo, isFalse);
    });
  });

  group('band detection (same as web)', () {
    test('FM, AM and web', () {
      expect(detectBand('Radio Mirchi 98.3', ''), Band.fm);
      expect(detectBand('Akashvani Bengaluru', ''), Band.am);
      expect(detectBand('Station 612 kHz', ''), Band.am);
      expect(detectBand('SomaFM Groove Salad', 'ambient'), Band.web);
    });
  });

  group('AIR matcher', () {
    Map<String, dynamic> raw(String name, {String cc = 'IN', String homepage = ''}) => {'name': name, 'countrycode': cc, 'homepage': homepage};
    test('matches AIR, Akashvani, Vividh Bharati, FM Gold', () {
      for (final n in ['All India Radio - Chennai', 'Akashvani Mysuru', 'Vividh Bharati', 'AIR FM Gold', 'News On AIR']) {
        expect(isAirStation(raw(n)), isTrue, reason: n);
      }
      expect(isAirStation(raw('Rainbow', homepage: 'https://newsonair.gov.in')), isTrue);
    });
    test('rejects look-alikes and non-Indian copies', () {
      expect(isAirStation(raw('Radio Fairplay')), isFalse);
      expect(isAirStation(raw('Radio Mirchi')), isFalse);
      expect(isAirStation(raw('All India Radio fan stream', cc: 'US')), isFalse);
    });
  });

  group('catalogue', () {
    test('featured streams are unique HTTPS non-playlist URLs', () {
      expect(featuredStations.length, greaterThanOrEqualTo(20));
      expect(featuredStations.map((s) => s.id).toSet().length, featuredStations.length);
      expect(featuredStations.map((s) => s.url).toSet().length, featuredStations.length);
      for (final s in featuredStations) {
        expect(s.url, startsWith('https://'), reason: s.name);
        expect(RegExp(r'\.(m3u8?|pls|asx)(\?|$)').hasMatch(s.url), isFalse, reason: s.name);
        expect(s.isFeatured, isTrue);
      }
    });
    test('anchor places start at Bengaluru', () {
      expect(anchorPlaces.first.city, 'Bengaluru');
      expect(anchorPlaces.length, greaterThanOrEqualTo(10));
    });
  });

  group('RadioBrowserApi helpers', () {
    test('toStations keeps http and https streams, drops playlist files and duplicate ids/urls', () {
      final out = RadioBrowserApi.toStations([
        {'stationuuid': '1', 'name': 'A', 'url_resolved': 'https://a/1'},
        {'stationuuid': '1', 'name': 'A again', 'url_resolved': 'https://a/2'},
        {'stationuuid': '2', 'name': 'B', 'url_resolved': 'https://a/1'},
        {'stationuuid': '3', 'name': 'Radio Kiss Kiss', 'url_resolved': 'http://wma08.fluidstream.net:4610/'},
        {'stationuuid': '4', 'name': 'D', 'url_resolved': 'https://a/4'},
        {'stationuuid': '5', 'name': 'Playlist', 'url_resolved': 'http://x/;listen.pls'},
        {'stationuuid': '6', 'name': 'M3U', 'url_resolved': 'https://x/stream.m3u?x=1'},
        {'stationuuid': '7', 'name': 'HLS', 'url_resolved': 'https://x/live.m3u8'},
        {'stationuuid': '8', 'name': 'Bad', 'url_resolved': 'rtsp://x/live'},
      ]);
      expect(out.map((s) => s.id), ['1', '3', '4', '7']);
    });

    test('https ranks a little above http, but http is not penalised into the red', () {
      final a = Station.fromRadioBrowser({'stationuuid': 'a', 'url_resolved': 'https://x', 'codec': 'MP3', 'clickcount': 50});
      final b = Station.fromRadioBrowser({'stationuuid': 'b', 'url_resolved': 'http://x', 'codec': 'MP3', 'clickcount': 50});
      expect(a.reliability, greaterThan(b.reliability));
      expect(b.reliability, greaterThanOrEqualTo(72));
    });

    test('placeFromNominatim picks city, state and country code', () {
      final p = RadioBrowserApi.placeFromNominatim({
        'address': {'town': 'Mysuru', 'state': 'Karnataka', 'country': 'India', 'country_code': 'in'}
      }, 12.3, 76.6)!;
      expect(p.city, 'Mysuru');
      expect(p.region, 'Karnataka');
      expect(p.countryCode, 'IN');
      expect(RadioBrowserApi.placeFromNominatim({'nope': 1}, 0, 0), isNull);
    });
  });
}
