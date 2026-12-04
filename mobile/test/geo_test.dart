import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/data/catalogue.dart';
import 'package:skyband/geo/astro.dart';
import 'package:skyband/geo/projection.dart';
import 'package:skyband/models/place.dart';

void main() {
  group('Orthographic', () {
    final o = Orthographic(lng0: 77.6, lat0: 12.97, radius: 200, center: const Offset(200, 300));

    test('the centre point projects to the centre and is visible', () {
      expect(o.project(77.6, 12.97), within(distance: 1e-6, from: const Offset(200, 300)));
      expect(o.visible(77.6, 12.97), isTrue);
      expect(o.visible(-102.4, -12.97), isFalse); // antipode
    });

    test('invert(project(x)) round-trips for visible points', () {
      final r = math.Random(3);
      for (var i = 0; i < 200; i++) {
        final lng = 77.6 + (r.nextDouble() - 0.5) * 140, lat = 12.97 + (r.nextDouble() - 0.5) * 120;
        if (lat.abs() > 89 || !o.visible(lng, lat)) continue;
        final back = o.invert(o.project(lng, lat))!;
        expect(angularDistance(back.lng, back.lat, lng, lat), lessThan(1e-6));
      }
      expect(o.invert(const Offset(0, 0)), isNull);
    });

    test('points behind the globe are pushed to the rim', () {
      final p = o.project(-100, 0);
      expect((p - const Offset(200, 300)).distance, closeTo(200, 1e-6));
    });

    test('night shading covers exactly the night side', () {
      final r = math.Random(5);
      for (var k = 0; k < 40; k++) {
        final ortho = Orthographic(lng0: r.nextDouble() * 360 - 180, lat0: r.nextDouble() * 160 - 80, radius: 100, center: const Offset(150, 150));
        final sunLat = r.nextDouble() * 46 - 23, sunLng = r.nextDouble() * 360 - 180;
        final night = ortho.nightPath(sunLat, sunLng);
        var wrong = 0, n = 0;
        for (var i = 0; i < 400; i++) {
          final s = Offset(50 + r.nextDouble() * 200, 50 + r.nextDouble() * 200);
          final ll = ortho.invert(s);
          if (ll == null || (s - const Offset(150, 150)).distance > 97) continue;
          final isNight = angularDistance(ll.lng, ll.lat, sunLng, sunLat) > 90.5;
          final isDay = angularDistance(ll.lng, ll.lat, sunLng, sunLat) < 89.5;
          if (!isNight && !isDay) continue; // right on the terminator
          n++;
          final inside = night?.contains(s) ?? false;
          if (inside != isNight) wrong++;
        }
        expect(wrong, lessThanOrEqualTo((n * 0.01).ceil()), reason: 'case $k: $wrong of $n wrong');
      }
    });
  });

  group('Equirect', () {
    test('round-trips and clamps panning to the world', () {
      final e = Equirect(size: const Size(400, 300), zoom: 2, offset: const Offset(30, -20));
      final back = e.invert(e.project(77.6, 12.9))!;
      expect(back.lng, closeTo(77.6, 1e-9));
      expect(back.lat, closeTo(12.9, 1e-9));
      final c = Equirect.clampOffset(const Size(400, 300), 1, const Offset(5000, 5000));
      expect(c.dx, lessThanOrEqualTo(200));
    });
  });

  group('great circle + distance', () {
    test('Bengaluru → London arc starts and ends at the cities and stays on the sphere', () {
      final pts = greatCircle(77.59, 12.97, -0.13, 51.5, steps: 20);
      expect(pts.first.lng, closeTo(77.59, 1e-6));
      expect(pts.last.lat, closeTo(51.5, 1e-6));
      expect(pts, hasLength(21));
      expect(angularDistance(77.59, 12.97, -0.13, 51.5), closeTo(72.3, 0.5));
    });
  });

  group('sun + local time', () {
    test('subsolar point: noon UTC at the June solstice is near (23.4N, 0E)', () {
      final s = subsolarPoint(DateTime.utc(2026, 6, 21, 12));
      expect(s.lat, closeTo(23.4, 0.3));
      expect(s.lng, closeTo(0, 0.01));
      expect(sunElevation(0, 0, DateTime.utc(2026, 6, 21, 12)), greaterThan(60));
      expect(sunElevation(0, 180, DateTime.utc(2026, 6, 21, 12)), lessThan(-60));
    });

    test('local time falls back to a longitude estimate and buckets like the web app', () {
      const p = Place(city: 'X', lat: 0, lng: 82.5); // +5.5h → rounds to +6h estimate
      final t = localTimeAt(p, DateTime.utc(2026, 12, 4, 15, 30));
      expect(t.estimated, isTrue);
      expect(t.hour, 21);
      expect(t.period, 'Evening'); // 9 PM is still Evening, as on the web
      expect(const LocalTime(23, 0, false).period, 'Late Night');
      expect(t.label, '9:30 PM');
      expect(const LocalTime(7, 0, false).period, 'Morning');
      expect(const LocalTime(12, 5, false).label, '12:05 PM');
      expect(const LocalTime(18, 0, false).vibeTags, contains('jazz'));
    });

    test('every built-in city has a time zone', () {
      expect(anchorPlaces.length, greaterThanOrEqualTo(78));
      for (final p in anchorPlaces) {
        expect(p.tz, isNotEmpty, reason: p.city);
      }
    });
  });
}
