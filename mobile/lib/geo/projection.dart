import 'dart:math' as math;
import 'dart:ui';

double _rad(double d) => d * math.pi / 180;
double _deg(double r) => r * 180 / math.pi;

/// Unit-sphere view coordinates: x right, y up, z toward the viewer.
typedef Vec3 = ({double x, double y, double z});

/// Orthographic globe, centred on (lng0, lat0). Points behind the horizon are pushed to the rim,
/// which keeps filled land shapes closed without a full clipping pass.
class Orthographic {
  Orthographic({required this.lng0, required this.lat0, required this.radius, required this.center});

  final double lng0;
  final double lat0;
  final double radius;
  final Offset center;

  Vec3 view(double lng, double lat) {
    final l = _rad(lng - lng0), p = _rad(lat), p0 = _rad(lat0);
    return (
      x: math.cos(p) * math.sin(l),
      y: math.cos(p0) * math.sin(p) - math.sin(p0) * math.cos(p) * math.cos(l),
      z: math.sin(p0) * math.sin(p) + math.cos(p0) * math.cos(p) * math.cos(l),
    );
  }

  bool visible(double lng, double lat) => view(lng, lat).z > 0;

  Offset toScreen(Vec3 v) => Offset(center.dx + radius * v.x, center.dy - radius * v.y);

  /// Projected point, clamped to the rim when behind the globe.
  Offset project(double lng, double lat) {
    final v = view(lng, lat);
    if (v.z >= 0) return toScreen(v);
    final n = math.sqrt(v.x * v.x + v.y * v.y);
    if (n < 1e-9) return toScreen((x: 1, y: 0, z: 0));
    return toScreen((x: v.x / n, y: v.y / n, z: 0));
  }

  /// Screen point back to (lng, lat), or null when off the globe.
  ({double lng, double lat})? invert(Offset s) {
    final x = (s.dx - center.dx) / radius, y = (center.dy - s.dy) / radius;
    final rho = math.sqrt(x * x + y * y);
    if (rho > 1) return null;
    if (rho < 1e-9) return (lng: lng0, lat: lat0);
    final c = math.asin(rho), p0 = _rad(lat0);
    final lat = math.asin(math.cos(c) * math.sin(p0) + y * math.sin(c) * math.cos(p0) / rho);
    final lng = _rad(lng0) + math.atan2(x * math.sin(c), rho * math.cos(p0) * math.cos(c) - y * math.sin(p0) * math.sin(c));
    return (lng: wrapLng(_deg(lng)), lat: _deg(lat));
  }

  /// The night side as seen on this globe: front half of the terminator plus the rim on the dark side.
  /// Null when there is no night to draw.
  Path? nightPath(double sunLat, double sunLng) {
    final s = view(sunLng, sunLat);
    if (s.z > 0.999) return null; // sun straight behind the viewer: all day
    if (s.z < -0.999) return Path()..addOval(Rect.fromCircle(center: center, radius: radius));
    // Orthonormal basis of the terminator plane (perpendicular to the sun vector).
    var ux = -s.y, uy = s.x, uz = 0.0;
    var un = math.sqrt(ux * ux + uy * uy + uz * uz);
    if (un < 1e-6) {
      ux = 0;
      uy = -s.z;
      uz = s.y;
      un = math.sqrt(uy * uy + uz * uz);
    }
    ux /= un;
    uy /= un;
    uz /= un;
    final vx = s.y * uz - s.z * uy, vy = s.z * ux - s.x * uz, vz = s.x * uy - s.y * ux;
    // Terminator meets the rim where its z is 0.
    final t1 = math.atan2(-uz, vz);
    final mid = t1 + math.pi / 2;
    final start = (math.cos(mid) * uz + math.sin(mid) * vz) >= 0 ? t1 : t1 + math.pi;
    final path = Path();
    const steps = 90;
    for (var i = 0; i <= steps; i++) {
      final t = start + math.pi * i / steps;
      final p = (x: math.cos(t) * ux + math.sin(t) * vx, y: math.cos(t) * uy + math.sin(t) * vy, z: 0.0);
      final o = toScreen(p);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    // Rim from the arc's end back to its start, around the dark side.
    final endP = (x: math.cos(start + math.pi) * ux + math.sin(start + math.pi) * vx, y: math.cos(start + math.pi) * uy + math.sin(start + math.pi) * vy);
    final startP = (x: math.cos(start) * ux + math.sin(start) * vx, y: math.cos(start) * uy + math.sin(start) * vy);
    final a0 = math.atan2(endP.y, endP.x), a1 = math.atan2(startP.y, startP.x);
    final darkDir = math.atan2(-s.y, -s.x);
    var sweep = a1 - a0;
    while (sweep <= 0) {
      sweep += 2 * math.pi;
    }
    // Two ways round the rim; take the one passing the dark direction.
    var off = darkDir - a0;
    while (off < 0) {
      off += 2 * math.pi;
    }
    if (off > sweep) sweep -= 2 * math.pi;
    for (var i = 1; i <= steps; i++) {
      final a = a0 + sweep * i / steps;
      path.lineTo(center.dx + radius * math.cos(a), center.dy - radius * math.sin(a));
    }
    path.close();
    return path;
  }
}

/// Plate carrée world map that fills [size] (2:1) and can be panned and zoomed.
class Equirect {
  Equirect({required this.size, this.zoom = 1, this.offset = Offset.zero});

  final Size size;
  final double zoom;
  final Offset offset;

  double get worldW => math.max(size.width, size.height * 2) * zoom;
  double get worldH => worldW / 2;

  Offset project(double lng, double lat) => Offset(
        size.width / 2 + offset.dx + (lng / 360) * worldW,
        size.height / 2 + offset.dy - (lat / 180) * worldH,
      );

  ({double lng, double lat})? invert(Offset s) {
    final lng = (s.dx - size.width / 2 - offset.dx) / worldW * 360;
    final lat = -(s.dy - size.height / 2 - offset.dy) / worldH * 180;
    if (lat.abs() > 90) return null;
    return (lng: wrapLng(lng), lat: lat);
  }

  /// Keeps the map covering the viewport.
  static Offset clampOffset(Size size, double zoom, Offset o) {
    final w = math.max(size.width, size.height * 2) * zoom, h = w / 2;
    final maxX = math.max(0.0, (w - size.width) / 2), maxY = math.max(0.0, (h - size.height) / 2);
    return Offset(o.dx.clamp(-maxX, maxX), o.dy.clamp(-maxY, maxY));
  }
}

double wrapLng(double lng) => ((lng + 540) % 360) - 180;

/// Points along the great circle from a to b (inclusive), for flight arcs.
List<({double lng, double lat})> greatCircle(double lng1, double lat1, double lng2, double lat2, {int steps = 64}) {
  final p1 = _rad(lat1), l1 = _rad(lng1), p2 = _rad(lat2), l2 = _rad(lng2);
  final a = [math.cos(p1) * math.cos(l1), math.cos(p1) * math.sin(l1), math.sin(p1)];
  final b = [math.cos(p2) * math.cos(l2), math.cos(p2) * math.sin(l2), math.sin(p2)];
  final dot = (a[0] * b[0] + a[1] * b[1] + a[2] * b[2]).clamp(-1.0, 1.0);
  final omega = math.acos(dot);
  if (omega < 1e-6) return [(lng: lng1, lat: lat1), (lng: lng2, lat: lat2)];
  final out = <({double lng, double lat})>[];
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    final k1 = math.sin((1 - t) * omega) / math.sin(omega), k2 = math.sin(t * omega) / math.sin(omega);
    final x = k1 * a[0] + k2 * b[0], y = k1 * a[1] + k2 * b[1], z = k1 * a[2] + k2 * b[2];
    out.add((lng: _deg(math.atan2(y, x)), lat: _deg(math.atan2(z, math.sqrt(x * x + y * y)))));
  }
  return out;
}

/// Angular distance in degrees.
double angularDistance(double lng1, double lat1, double lng2, double lat2) {
  final c = math.sin(_rad(lat1)) * math.sin(_rad(lat2)) + math.cos(_rad(lat1)) * math.cos(_rad(lat2)) * math.cos(_rad(lng2 - lng1));
  return _deg(math.acos(c.clamp(-1.0, 1.0)));
}
