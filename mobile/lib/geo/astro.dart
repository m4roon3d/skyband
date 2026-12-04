import 'dart:math' as math;

import 'package:timezone/timezone.dart' as tz;

import '../models/place.dart';

/// Where the sun is overhead right now: same approximation as the web app's day/night terminator.
({double lat, double lng}) subsolarPoint(DateTime nowUtc) {
  final u = nowUtc.toUtc();
  final start = DateTime.utc(u.year, 1, 1);
  final dayOfYear = u.difference(start).inSeconds / 86400.0 + 1;
  final decl = -23.44 * math.cos((2 * math.pi / 365) * (dayOfYear + 10));
  var lng = (12 - (u.hour + u.minute / 60.0)) * 15;
  lng = ((lng + 540) % 360) - 180;
  return (lat: decl, lng: lng);
}

double _rad(double d) => d * math.pi / 180;

/// Sun elevation (degrees) at a place: > 0 day, < 0 night.
double sunElevation(double lat, double lng, DateTime nowUtc) {
  final s = subsolarPoint(nowUtc);
  final cosc = math.sin(_rad(lat)) * math.sin(_rad(s.lat)) + math.cos(_rad(lat)) * math.cos(_rad(s.lat)) * math.cos(_rad(lng - s.lng));
  return 90 - math.acos(cosc.clamp(-1.0, 1.0)) * 180 / math.pi;
}

class LocalTime {
  const LocalTime(this.hour, this.minute, this.estimated);
  final int hour;
  final int minute;
  final bool estimated;

  String get label {
    final h12 = hour % 12 == 0 ? 12 : hour % 12;
    return '$h12:${minute.toString().padLeft(2, '0')} ${hour >= 12 ? 'PM' : 'AM'}';
  }

  /// Same buckets and vibe tags as the web app.
  String get period => hour >= 5 && hour < 11
      ? 'Morning'
      : hour >= 11 && hour < 17
          ? 'Daytime'
          : hour >= 17 && hour < 22
              ? 'Evening'
              : 'Late Night';

  List<String> get vibeTags => switch (period) {
        'Morning' => const ['news', 'pop', 'fm', 'talk'],
        'Daytime' => const ['pop', 'indie', 'rock', 'hits', 'fm'],
        'Evening' => const ['jazz', 'soul', 'chill', 'lounge', 'electronic'],
        _ => const ['ambient', 'lofi', 'classical', 'jazz', 'chill', 'downtempo'],
      };
}

bool _tzReady = false;

/// Call once with the timezone database loaded (main.dart); tests can skip it and get the longitude estimate.
void markTimeZonesReady() => _tzReady = true;

LocalTime localTimeAt(Place p, DateTime nowUtc) {
  if (_tzReady && p.tz.isNotEmpty) {
    try {
      final t = tz.TZDateTime.from(nowUtc.toUtc(), tz.getLocation(p.tz));
      return LocalTime(t.hour, t.minute, false);
    } catch (_) {/* unknown zone: estimate */}
  }
  final t = nowUtc.toUtc().add(Duration(hours: (p.lng / 15).round()));
  return LocalTime(t.hour, t.minute, true);
}
