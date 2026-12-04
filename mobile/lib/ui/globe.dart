import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../geo/astro.dart';
import '../geo/projection.dart';
import '../models/place.dart';
import '../models/station.dart';
import '../state/app_state.dart';
import 'common.dart';
import 'theme.dart';

/// Natural Earth 110m land outlines (the same data the web globe draws), bundled as an asset.
class LandData {
  static List<Float32List> rings = const [];

  static Future<void> load() async {
    try {
      final raw = jsonDecode(await rootBundle.loadString('assets/land-110m.json'));
      if (raw is List) {
        rings = [
          for (final r in raw)
            if (r is List) Float32List.fromList(r.map((v) => (v as num).toDouble()).toList()),
        ];
      }
    } catch (_) {
      rings = const [];
    }
  }
}

/// Globe zoom per scope: the whole globe stays in view, a little closer for local scopes.
double zoomForScope(Scope s) => switch (s) {
      Scope.nearby => 1.5,
      Scope.city => 1.4,
      Scope.region => 1.25,
      Scope.country => 1.1,
      Scope.world => 0.95,
    };

/// Flat-map zoom per scope.
double flatZoomForScope(Scope s) => switch (s) {
      Scope.nearby => 3.2,
      Scope.city => 3.0,
      Scope.region => 2.2,
      Scope.country => 1.6,
      Scope.world => 1.0,
    };

/// The drawn map: an orthographic globe or a flat world map, both native.
class GlobeMap extends StatefulWidget {
  const GlobeMap({super.key, required this.flat, this.topInset = 0, this.bottomInset = 0});

  final bool flat;

  /// Space covered by floating UI, so the globe centres in what's visible.
  final double topInset;
  final double bottomInset;

  @override
  State<GlobeMap> createState() => _GlobeMapState();
}

class _GlobeMapState extends State<GlobeMap> with TickerProviderStateMixin {
  late final AnimationController _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  Timer? _minute; // night shading moves slowly: repaint once a minute, not every frame

  double lng0 = 77.6, lat0 = 12;
  double zoom = 2.2;
  double flatZoom = 1, flatZoomStart = 1;
  Offset flatOffset = Offset.zero;

  // Fly animation endpoints.
  double _fromLng = 0, _fromLat = 0, _fromZoom = 1, _toLng = 0, _toLat = 0, _toZoom = 1;
  int _seenMove = -1;
  Scope? _seenScope;
  Size? _size;
  double _zoomStart = 1;
  Offset? _lastFocal;

  @override
  void initState() {
    super.initState();
    _fly.addListener(_onFly);
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(GlobeMap old) {
    super.didUpdateWidget(old);
    if (old.flat != widget.flat) _centreFlat(AppScope.read(context));
  }

  @override
  void dispose() {
    _fly.dispose();
    _minute?.cancel();
    super.dispose();
  }

  void _onFly() {
    final t = Curves.easeInOutCubic.transform(_fly.value);
    setState(() {
      var d = _toLng - _fromLng;
      if (d > 180) d -= 360;
      if (d < -180) d += 360;
      lng0 = wrapLng(_fromLng + d * t);
      lat0 = _fromLat + (_toLat - _fromLat) * t;
      zoom = _fromZoom + (_toZoom - _fromZoom) * t;
    });
  }

  void _syncTo(AppState app) {
    if (_seenMove == app.moveSeq && _seenScope == app.scope) return;
    final first = _seenMove == -1;
    _seenMove = app.moveSeq;
    _seenScope = app.scope;
    _fromLng = lng0;
    _fromLat = lat0;
    _fromZoom = zoom;
    _toLng = app.place.lng;
    _toLat = app.place.lat.clamp(-60.0, 60.0);
    _toZoom = zoomForScope(app.scope);
    _centreFlat(app);
    if (first) {
      lng0 = _toLng;
      lat0 = _toLat;
      zoom = _toZoom;
      return;
    }
    // Start the flight after this frame: animating during build is not allowed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fly.forward(from: 0);
    });
  }

  /// Flat map: zoom for the scope and put the place in the middle of the visible area.
  void _centreFlat(AppState app) {
    final size = _size;
    if (size == null) return;
    flatZoom = flatZoomForScope(app.scope);
    final e = Equirect(size: size, zoom: flatZoom);
    final target = _area(size).center;
    final at = e.project(app.place.lng, app.place.lat);
    flatOffset = Equirect.clampOffset(size, flatZoom, target - at);
  }

  Rect _area(Size size) => Rect.fromLTRB(0, widget.topInset, size.width, size.height - widget.bottomInset);

  Orthographic _ortho(Size size) {
    final a = _area(size);
    final base = math.min(a.width, a.height) * 0.43;
    return Orthographic(lng0: lng0, lat0: lat0, radius: base * zoom, center: a.center);
  }

  Equirect _equi(Size size) => Equirect(size: size, zoom: flatZoom, offset: flatOffset);

  Offset? _project(Size size, double lng, double lat) {
    if (widget.flat) return _equi(size).project(lng, lat);
    final o = _ortho(size);
    return o.visible(lng, lat) ? o.project(lng, lat) : null;
  }

  void _onTap(TapUpDetails d, Size size, AppState app) {
    final list = app.visibleStations;
    Station? best;
    var bestDist = 22.0;
    for (final s in list.where((s) => s.hasGeo).take(200)) {
      final p = _project(size, s.lng!, s.lat!);
      if (p == null) continue;
      final dist = (p - d.localPosition).distance;
      if (dist < bestDist) {
        bestDist = dist;
        best = s;
      }
    }
    if (best != null) {
      AppScope.read(context).playFrom(list, best);
      return;
    }
    final ll = widget.flat ? _equi(size).invert(d.localPosition) : _ortho(size).invert(d.localPosition);
    if (ll != null) AppScope.read(context).tuneTo(ll.lat, ll.lng);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      if (_size != size) {
        _size = size;
        _centreFlat(app);
      }
      _syncTo(app);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _onTap(d, size, app),
        onScaleStart: (d) {
          _fly.stop();
          _zoomStart = zoom;
          flatZoomStart = flatZoom;
          _lastFocal = d.localFocalPoint;
        },
        onScaleUpdate: (d) {
          final last = _lastFocal ?? d.localFocalPoint;
          final delta = d.localFocalPoint - last;
          _lastFocal = d.localFocalPoint;
          setState(() {
            if (widget.flat) {
              flatZoom = (flatZoomStart * d.scale).clamp(1.0, 8.0);
              flatOffset = Equirect.clampOffset(size, flatZoom, flatOffset + delta);
            } else {
              zoom = (_zoomStart * d.scale).clamp(0.7, 7.0);
              final r = _ortho(size).radius;
              lng0 = wrapLng(lng0 - delta.dx / r * 180 / math.pi);
              lat0 = (lat0 + delta.dy / r * 180 / math.pi).clamp(-80.0, 80.0);
            }
          });
        },
        child: RepaintBoundary(
          child: CustomPaint(
            size: size,
            painter: _MapPainter(
              flat: widget.flat,
              ortho: _ortho(size),
              equi: _equi(size),
              palette: app.palette,
              stations: app.visibleStations,
              current: app.current,
              place: app.place,
              from: app.flightFrom,
              arcProgress: _fly.isAnimating ? _fly.value : 1,
              shading: app.shading,
              now: app.now(),
            ),
          ),
        ),
      );
    });
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter({
    required this.flat,
    required this.ortho,
    required this.equi,
    required this.palette,
    required this.stations,
    required this.current,
    required this.place,
    required this.from,
    required this.arcProgress,
    required this.shading,
    required this.now,
  });

  final bool flat;
  final Orthographic ortho;
  final Equirect equi;
  final SkyPalette palette;
  final List<Station> stations;
  final Station? current;
  final Place place;
  final Place? from;
  final double arcProgress;
  final bool shading;
  final DateTime now;

  static final List<Offset> _stars = () {
    final r = math.Random(7);
    return List.generate(90, (_) => Offset(r.nextDouble(), r.nextDouble()));
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    canvas.drawRect(Offset.zero & size, Paint()..color = p.bg);
    if (p.stars) {
      final sp = Paint()..color = p.soft.withValues(alpha: 0.35);
      for (var i = 0; i < _stars.length; i++) {
        canvas.drawCircle(Offset(_stars[i].dx * size.width, _stars[i].dy * size.height), i % 3 == 0 ? 1.1 : 0.6, sp);
      }
    }
    flat ? _paintFlat(canvas, size) : _paintGlobe(canvas, size);
  }

  // ------------------------------------------------------------------ globe
  void _paintGlobe(Canvas canvas, Size size) {
    final p = palette, o = ortho, c = o.center, r = o.radius;
    // Soft accent halo, then the ocean.
    canvas.drawCircle(
      c,
      r * 1.12,
      Paint()
        ..shader = RadialGradient(colors: [
          p.accent.withValues(alpha: 0),
          p.accent.withValues(alpha: 0.12),
          p.accent.withValues(alpha: 0),
        ], stops: const [0.86, 0.93, 1]).createShader(Rect.fromCircle(center: c, radius: r * 1.12)),
    );
    final sphere = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()..shader = RadialGradient(center: const Alignment(-0.2, -0.3), radius: 1.0, colors: [p.ocean1, p.ocean2]).createShader(sphere),
    );
    canvas.save();
    canvas.clipPath(Path()..addOval(sphere));

    // Graticule, 30° apart.
    final grat = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = p.lineBase.withValues(alpha: 0.06);
    for (var lng = -180.0; lng < 180; lng += 30) {
      _polyline(canvas, [for (var lat = -90.0; lat <= 90; lat += 4) (lng: lng, lat: lat)], grat);
    }
    for (var lat = -60.0; lat <= 60; lat += 30) {
      _polyline(canvas, [for (var lng = -180.0; lng <= 180; lng += 4) (lng: lng, lat: lat)], grat);
    }

    // Land.
    final land = Path();
    for (final ring in LandData.rings) {
      var anyVisible = false;
      for (var i = 0; i < ring.length; i += 2) {
        if (o.visible(ring[i], ring[i + 1])) {
          anyVisible = true;
          break;
        }
      }
      if (!anyVisible) continue;
      for (var i = 0; i < ring.length; i += 2) {
        final pt = o.project(ring[i], ring[i + 1]);
        i == 0 ? land.moveTo(pt.dx, pt.dy) : land.lineTo(pt.dx, pt.dy);
      }
      land.close();
    }
    canvas.drawPath(land, Paint()..color = p.land);
    canvas.drawPath(
        land,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6
          ..color = p.bg.withValues(alpha: 0.35));

    // Night side.
    if (shading) {
      final sun = subsolarPoint(now);
      final night = o.nightPath(sun.lat, sun.lng);
      if (night != null) canvas.drawPath(night, Paint()..color = p.night.withValues(alpha: p.nightOpacity));
    }

    _paintDots(canvas, (lng, lat) => o.visible(lng, lat) ? o.project(lng, lat) : null);
    _paintArc(canvas, (lng, lat) => o.visible(lng, lat) ? o.project(lng, lat) : null);
    canvas.restore();
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = p.rim);
    _paintPin(canvas, o.visible(place.lng, place.lat) ? o.project(place.lng, place.lat) : null);
  }

  void _polyline(Canvas canvas, List<({double lng, double lat})> pts, Paint paint) {
    final path = Path();
    var pen = false;
    for (final q in pts) {
      if (!ortho.visible(q.lng, q.lat)) {
        pen = false;
        continue;
      }
      final s = ortho.project(q.lng, q.lat);
      pen ? path.lineTo(s.dx, s.dy) : path.moveTo(s.dx, s.dy);
      pen = true;
    }
    canvas.drawPath(path, paint);
  }

  // ------------------------------------------------------------------ flat
  void _paintFlat(Canvas canvas, Size size) {
    final p = palette, e = equi;
    final tl = e.project(-180, 90), br = e.project(180, -90);
    final world = Rect.fromPoints(tl, br);
    canvas.drawRect(world, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [p.ocean1, p.ocean2]).createShader(world));
    canvas.save();
    canvas.clipRect(world);
    final grat = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = p.lineBase.withValues(alpha: 0.06);
    for (var lng = -180.0; lng <= 180; lng += 30) {
      canvas.drawLine(e.project(lng, 90), e.project(lng, -90), grat);
    }
    for (var lat = -60.0; lat <= 60; lat += 30) {
      canvas.drawLine(e.project(-180, lat), e.project(180, lat), grat);
    }
    final land = Path();
    for (final ring in LandData.rings) {
      double? prevLng;
      for (var i = 0; i < ring.length; i += 2) {
        final pt = e.project(ring[i], ring[i + 1]);
        final jump = prevLng != null && (ring[i] - prevLng).abs() > 180;
        (i == 0 || jump) ? land.moveTo(pt.dx, pt.dy) : land.lineTo(pt.dx, pt.dy);
        prevLng = ring[i];
      }
      land.close();
    }
    canvas.drawPath(land, Paint()..color = p.land);
    if (shading) {
      // Night: one smooth shape from the terminator line to the dark pole.
      final sun = subsolarPoint(now);
      final dec = sun.lat * math.pi / 180;
      final tanDec = math.tan(dec.abs() < 0.001 ? 0.001 : dec);
      final night = Path();
      const step = 1.0;
      for (var lng = -180.0; lng <= 180; lng += step) {
        final h = (lng - sun.lng) * math.pi / 180;
        final termLat = math.atan(-math.cos(h) / tanDec) * 180 / math.pi;
        final pt = e.project(lng, termLat);
        lng == -180 ? night.moveTo(pt.dx, pt.dy) : night.lineTo(pt.dx, pt.dy);
      }
      // Close round the pole that is in darkness (south when the sun is north of the equator).
      final pole = dec > 0 ? -90.0 : 90.0;
      final a = e.project(180, pole), b = e.project(-180, pole);
      night
        ..lineTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..close();
      canvas.drawPath(night, Paint()..color = p.night.withValues(alpha: p.nightOpacity));
    }
    _paintDots(canvas, (lng, lat) => e.project(lng, lat));
    _paintArc(canvas, (lng, lat) => e.project(lng, lat), breakAtDateline: true);
    canvas.restore();
    _paintPin(canvas, e.project(place.lng, place.lat));
  }

  // ------------------------------------------------------------------ shared layers
  void _paintDots(Canvas canvas, Offset? Function(double lng, double lat) proj) {
    for (final s in stations.where((s) => s.hasGeo).take(200)) {
      final pt = proj(s.lng!, s.lat!);
      if (pt == null) continue;
      final isCur = current == s;
      final col = isCur ? palette.accent : palette.signal(s.reliability);
      canvas.drawCircle(pt, isCur ? 10 : 6, Paint()..color = col.withValues(alpha: 0.18));
      canvas.drawCircle(pt, isCur ? 4.5 : 2.6, Paint()..color = col);
    }
  }

  void _paintArc(Canvas canvas, Offset? Function(double lng, double lat) proj, {bool breakAtDateline = false}) {
    final f = from;
    if (f == null) return;
    final pts = greatCircle(f.lng, f.lat, place.lng, place.lat, steps: 80);
    final n = (pts.length * arcProgress.clamp(0.0, 1.0)).ceil();
    final path = Path();
    var pen = false;
    double? prevLng;
    for (var i = 0; i < n; i++) {
      final q = pts[i];
      final s = proj(q.lng, q.lat);
      final jump = breakAtDateline && prevLng != null && (q.lng - prevLng).abs() > 180;
      prevLng = q.lng;
      if (s == null || jump) {
        pen = false;
        if (s == null) continue;
      }
      pen ? path.lineTo(s.dx, s.dy) : path.moveTo(s.dx, s.dy);
      pen = true;
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..color = palette.accent;
    // Dashed.
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, math.min(d + 6, m.length)), paint);
        d += 11;
      }
    }
  }

  void _paintPin(Canvas canvas, Offset? pt) {
    if (pt == null) return;
    canvas.drawCircle(
        pt,
        20,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = palette.accent.withValues(alpha: 0.5));
    canvas.drawCircle(pt, 7.5, Paint()..color = palette.bg);
    canvas.drawCircle(pt, 5.5, Paint()..color = palette.accent);
  }

  @override
  bool shouldRepaint(covariant _MapPainter old) => true;
}
