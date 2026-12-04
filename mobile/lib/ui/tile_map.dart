import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import 'common.dart';
import '../models/place.dart';

/// Street and Satellite views: the same keyless Esri tiles as the web app.
class TileMap extends StatefulWidget {
  const TileMap({super.key, required this.satellite});

  final bool satellite;

  @override
  State<TileMap> createState() => _TileMapState();
}

class _TileMapState extends State<TileMap> {
  final _map = MapController();
  bool _ready = false;
  int _seenMove = -1;

  static double zoomFor(AppState app) => switch (app.scope) {
        Scope.nearby => 10,
        Scope.city => 10,
        Scope.region => 7,
        Scope.country => 5,
        Scope.world => 2.5,
      };

  void _sync(AppState app) {
    if (!_ready || _seenMove == app.moveSeq) return;
    _seenMove = app.moveSeq;
    _map.move(LatLng(app.place.lat, app.place.lng), zoomFor(app));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync(app);
    });
    final list = app.visibleStations;
    final base = widget.satellite
        ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
        : 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}';
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: LatLng(app.place.lat, app.place.lng),
        initialZoom: zoomFor(app),
        minZoom: 2,
        maxZoom: 17,
        backgroundColor: p.bg,
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
        onMapReady: () {
          _ready = true;
          _seenMove = app.moveSeq;
        },
        onTap: (_, point) => AppScope.read(context).tuneTo(point.latitude, point.longitude),
      ),
      children: [
        TileLayer(urlTemplate: base, userAgentPackageName: 'io.github.m4roon3d.skyband', maxNativeZoom: 17),
        if (widget.satellite)
          TileLayer(
            urlTemplate: 'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
            userAgentPackageName: 'io.github.m4roon3d.skyband',
            maxNativeZoom: 17,
          ),
        MarkerLayer(
          markers: [
            for (final s in list.where((s) => s.hasGeo).take(200))
              Marker(
                point: LatLng(s.lat!, s.lng!),
                width: 18,
                height: 18,
                child: GestureDetector(
                  onTap: () => AppScope.read(context).playFrom(list, s),
                  child: Container(
                    decoration: BoxDecoration(
                      color: app.current == s ? p.accent : p.signal(s.reliability),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
              ),
            Marker(
              point: LatLng(app.place.lat, app.place.lng),
              width: 30,
              height: 30,
              child: Icon(Icons.location_on, color: p.accent, size: 30),
            ),
          ],
        ),
        Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Text('Esri, HERE, Garmin', style: TextStyle(fontSize: 9, color: widget.satellite ? Colors.white70 : Colors.black54)),
          ),
        ),
      ],
    );
  }
}
